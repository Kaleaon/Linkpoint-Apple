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
    case terrainSculpt
    case places
    case outfits
    case scriptDebug
    case toolsMenu
    case ao
    case voiceMixer
    case rlvaAudit
    case lovenseControl
    case avatarHealth
    case animationExplorer

    var hostKind: DockedHostKind {
        switch self {
        case .quickPrefs, .cameraControls, .phototools, .eepEditor,
             .poser, .bodyShape, .buildStudio, .terrainSculpt,
             .places, .outfits, .scriptDebug,
             .ao, .animationExplorer:
            return .dockedViewport
        case .toolsMenu, .voiceMixer, .rlvaAudit, .lovenseControl,
             .avatarHealth:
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
            max(0, DockedViewportPolicy.sanitised(keyboardHeight))
        )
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
            max(minimumExpandedHeight, available * expandedFraction)
        )
        let compact = min(
            expanded,
            max(minimumCompactHeight, available * compactFraction)
        )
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
                for: detent, geometry: geometry, peekHeight: peekHeight
            ),
            handleTouchHeight: DockedViewportPolicy.minimumTouchTarget,
            indicatorDotCount: DockedViewportPolicy.indicatorDotCount,
            presentsScrim: tool.presentsScrim,
            viewportRemainsInteractive: docked,
            chevronPointsUp: DockedViewportPolicy.chevronPointsUp(detent: detent),
            accessibilityLabel: "Docked panel",
            accessibilityValue: "\(detent)"
        )
    }
}

// MARK: - Cycle 573: AO docked-viewport convergence

// Verify pass over cycle 572 (AO .dockedViewport, no scrim,
// detents, velocity snap, safe-area/keyboard geometry, 44pt
// touch target, VoiceOver label/value) found three gaps in
// the contract: no Escape-equivalent collapse, no focus /
// VoiceOver return on collapse or dismiss, and AO live
// preview only implicit in viewportRemainsInteractive.
// iOS parameters: the Escape equivalents are the VoiceOver
// escape gesture (two-finger scrub), a hardware-keyboard
// Escape key, a downward swipe past peek, the header
// chevron, and an explicit close button. Collapse is
// two-stage so a stray escape never loses the tool:
// expanded/compact -> peek (tool stays open, preview stays
// live, focus stays on the handle), peek -> dismiss (focus
// returns to the invoking control, or to the viewport when
// that control no longer exists). The close button is the
// one deliberate single-step dismiss from any detent.

/// Ways the user asks the dock to collapse or close.
enum DockedCollapseTrigger: Equatable, CaseIterable {
    case swipeDown
    case voiceOverEscape
    case hardwareEscapeKey
    case chevronTap
    case closeButton

    /// Escape-equivalents share the two-stage behaviour;
    /// only the close button dismisses in one step.
    var isEscapeEquivalent: Bool { self != .closeButton }
}

enum DockedCollapseOutcome: Equatable {
    case collapseToPeek
    case dismissTool
    case noChange
}

/// Where keyboard / VoiceOver focus lands afterwards.
enum DockedFocusReturnTarget: Equatable {
    case dockHandle
    case invokingControl
    case viewport
}

struct DockedCollapsePlan: Equatable {
    var outcome: DockedCollapseOutcome
    /// Nil exactly when the tool is dismissed.
    var resultingDetent: DockedViewportDetent?
    var focusReturn: DockedFocusReturnTarget
    /// Posted via UIAccessibility announcement; nil when
    /// focus movement alone already speaks the change.
    var voiceOverAnnouncement: String?
    /// AO and the other docked tools preview against the
    /// live scene: true while the dock is open at any
    /// detent, false once dismissed or for modal tools.
    var previewRemainsLive: Bool
    var toolRemainsOpen: Bool
}

extension DockedViewportHostPlan {
    /// Explicit live-preview contract (cycle 573): a docked
    /// tool never pauses or covers the scene it previews.
    var previewRemainsLive: Bool { viewportRemainsInteractive }
}

extension DockedViewportPolicy {
    /// Live preview is a property of the host, not the
    /// detent: peek previews exactly as expanded does.
    static func previewRemainsLive(tool: DockedWorldTool) -> Bool {
        tool.hostKind == .dockedViewport
    }

    /// A downward swipe dismisses only from at/below peek:
    /// dragged under half the peek height, or flung down
    /// while already at peek height. Above peek the same
    /// gesture is an ordinary snap (resolveSnapDetent), so
    /// one swipe can never jump expanded -> dismissed.
    static func swipeDismisses(
        currentHeight: Double,
        velocityPointsPerSecond: Double,
        geometry: DockedViewportGeometry,
        peekHeight: Double = defaultPeekHeight
    ) -> Bool {
        guard currentHeight.isFinite else { return false }
        let peekH = height(for: .peek, geometry: geometry,
                           peekHeight: peekHeight)
        if currentHeight < peekH * 0.5 { return true }
        return currentHeight <= peekH
            && sanitised(velocityPointsPerSecond) >= flingVelocityThreshold
    }

    static func collapsePlan(
        tool: DockedWorldTool,
        detent: DockedViewportDetent,
        trigger: DockedCollapseTrigger,
        invokingControlAvailable: Bool = true
    ) -> DockedCollapsePlan {
        let dismissFocus: DockedFocusReturnTarget =
            invokingControlAvailable ? .invokingControl : .viewport
        guard tool.hostKind == .dockedViewport else {
            // Modal tools have no peek stage: escape/close
            // dismiss the sheet, chevron/swipe do nothing.
            switch trigger {
            case .voiceOverEscape, .hardwareEscapeKey, .closeButton:
                return DockedCollapsePlan(
                    outcome: .dismissTool, resultingDetent: nil,
                    focusReturn: dismissFocus,
                    voiceOverAnnouncement: nil,
                    previewRemainsLive: false, toolRemainsOpen: false
                )
            case .swipeDown, .chevronTap:
                return DockedCollapsePlan(
                    outcome: .noChange, resultingDetent: detent,
                    focusReturn: .dockHandle,
                    voiceOverAnnouncement: nil,
                    previewRemainsLive: false, toolRemainsOpen: true
                )
            }
        }
        if trigger == .closeButton || detent == .peek {
            return DockedCollapsePlan(
                outcome: .dismissTool, resultingDetent: nil,
                focusReturn: dismissFocus,
                voiceOverAnnouncement: "Panel closed",
                previewRemainsLive: false, toolRemainsOpen: false
            )
        }
        return DockedCollapsePlan(
            outcome: .collapseToPeek, resultingDetent: .peek,
            focusReturn: .dockHandle,
            voiceOverAnnouncement: "Docked panel, peek",
            previewRemainsLive: true, toolRemainsOpen: true
        )
    }
}

// MARK: - Cycle 582: modal-only overlay gating

// Android PR #645 (merge 906752ac, head f96e0097):
// anyOverlayOpen gates a tool only when its presentation
// is MODAL_SHEET and no longer includes the expanded
// Camera Controls dock, so hardware keyboard and gamepad
// locomotion stay live while a non-modal docked panel is
// open. Every modal/blocking surface still gates.
// iOS already had the classification (cycles 569/572/573)
// and the WorldInput overlayOpen gate; the missing piece
// was the surface -> overlayOpen resolver, plus the
// avatarHealth modal tool Android lists and iOS lacked.
//
// iOS parameters: single window, touch joystick beside
// hardware input, viewport focus defaults false until a
// surface tap affirmatively gains it, a focused text
// field suppresses every world binding, and the gamepad
// bypasses only the viewport-focus gate. Safe areas and
// the software keyboard stay shell-owned geometry (569).
// Defects not copied: Android source-grep contract
// tests, and counting Camera Controls twice (tool case
// plus a separate expanded flag) in the gate.

/// Modal/blocking surfaces that gate world input even
/// with no tool open — Android's thirteen retained
/// anyOverlayOpen terms, verbatim in meaning.
struct ModalOverlaySurfaces: Equatable {
    var selectedPick = false
    var sharedMediaTarget = false
    var hudMenuOpen = false
    var hudEditLayoutMode = false
    var chatMiniFeedExpanded = false
    var snapshotPreviewShown = false
    var capturing360 = false
    var pendingTeleportPrompt = false
    var pendingChatCommandPrompt = false
    var groupInspectorShown = false
    var parcelInspectorShown = false
    var activeTeleport = false
    var activeError = false

    var anyBlocking: Bool {
        selectedPick || sharedMediaTarget || hudMenuOpen
            || hudEditLayoutMode || chatMiniFeedExpanded
            || snapshotPreviewShown || capturing360
            || pendingTeleportPrompt || pendingChatCommandPrompt
            || groupInspectorShown || parcelInspectorShown
            || activeTeleport || activeError
    }
}

/// What the shell may feed the world this frame.
struct DockedHardwareInputPlan: Equatable {
    var overlayOpen: Bool
    var keyboardLocomotionAllowed: Bool
    var gamepadLocomotionAllowed: Bool
    var touchJoystickAllowed: Bool
    /// Tab/Shift-Tab/Enter/Space/Escape/arrows belong to
    /// the focused panel, not the world.
    var navigationKeysPassThrough: Bool
}

extension DockedViewportPolicy {
    /// The overlayOpen value for WorldInput: modal tools
    /// and blocking surfaces only. A docked tool — Camera
    /// Controls included, however it is expanded — never
    /// gates by itself.
    static func overlayOpen(
        activeTool: DockedWorldTool?,
        cameraControlsExpanded: Bool,
        surfaces: ModalOverlaySurfaces = ModalOverlaySurfaces()
    ) -> Bool {
        _ = cameraControlsExpanded // non-modal dock (645)
        return activeTool?.hostKind == .modalSheet
            || surfaces.anyBlocking
    }

    static func hardwareInputPlan(
        worldActive: Bool,
        viewportFocused: Bool,
        textInputFocused: Bool,
        activeTool: DockedWorldTool?,
        cameraControlsExpanded: Bool,
        surfaces: ModalOverlaySurfaces = ModalOverlaySurfaces()
    ) -> DockedHardwareInputPlan {
        let overlay = overlayOpen(
            activeTool: activeTool,
            cameraControlsExpanded: cameraControlsExpanded,
            surfaces: surfaces
        )
        let shared = worldActive && !overlay && !textInputFocused
        let keyboard = shared && viewportFocused
        return DockedHardwareInputPlan(
            overlayOpen: overlay,
            keyboardLocomotionAllowed: keyboard,
            gamepadLocomotionAllowed: shared,
            touchJoystickAllowed: shared,
            navigationKeysPassThrough: !keyboard
        )
    }

    /// Held axes clear exactly on the gate transitions
    /// WorldInput already enforces: overlay opening,
    /// viewport focus lost, text field gaining focus.
    /// Opening or closing a docked panel alone clears
    /// nothing.
    static func shouldClearHeldAxes(
        previousOverlayOpen: Bool, overlayOpen: Bool,
        previousViewportFocused: Bool, viewportFocused: Bool,
        previousTextInputFocused: Bool, textInputFocused: Bool
    ) -> Bool {
        (!previousOverlayOpen && overlayOpen)
            || (previousViewportFocused && !viewportFocused)
            || (!previousTextInputFocused && textInputFocused)
    }
}

// MARK: - Cycle 1107: terrain sculpt docks
//
// Android 4f80484a pins TERRAIN_SCULPT in the
// DOCKED_VIEWPORT set (DesktopMousePipelineTest
// dockedViewportToolsAndCamControlsReleasePointerCapture:
// QUICK_PREFS/AO/PHOTOTOOLS/EEP_EDITOR/POSER/PLACES/
// BODY_SHAPE/OUTFITS/ANIMATION_EXPLORER/BUILD_STUDIO/
// TERRAIN_SCULPT/SCRIPT_DEBUG; camera controls are a
// separate flag there, a tool case here). iOS had no
// terrainSculpt case at all, so the tool could only
// mount modal or not at all. Terrain sculpting is a
// live-preview tool: in iOS parameters (touch,
// single-window, safe areas, scene lifecycle) it docks
// non-modally over the live viewport like buildStudio --
// no scrim, preview live, touch joystick and hardware
// locomotion ungated, collapse detents as for any docked
// tool. PLACES/OUTFITS/SCRIPT_DEBUG were not claimed
// in cycle 1107; session 2013 adds them (below), so
// the iOS docked set now matches Android's pinned
// twelve plus cameraControls (a flag there). Host
// views/menu wiring for the three stay owed.

extension DockedWorldTool {
    /// Exact docked set, pinned like Android's test so a
    /// tool cannot silently drift modal (or docked).
    static var dockedViewportTools: Set<DockedWorldTool> {
        Set(allCases.filter { $0.hostKind == .dockedViewport })
    }

    /// Exact modal set (complement of the docked set).
    static var modalSheetTools: Set<DockedWorldTool> {
        Set(allCases.filter { $0.hostKind == .modalSheet })
    }
}

// MARK: - Session 2013: places/outfits/scriptDebug dock
//
// Completes the Android 4f80484a pinned DOCKED_VIEWPORT
// set on iOS (cycle 1107 took terrainSculpt and left
// these three owed). Places (landmarks/teleport
// preview), outfits (try-on preview) and script debug
// (console over the live scene) are live-preview tools:
// in iOS parameters (touch, single-window, safe areas,
// scene lifecycle) they dock non-modally -- no scrim,
// preview live, overlay gate open, detents/collapse as
// for any docked tool. This is classification only:
// OutfitsView/ScriptDebugConsoleView exist but are not
// yet mounted in the docked host, and there is no iOS
// places host view; that wiring stays owed and is not
// claimed here. UNVERIFIED-ON-APPLE.

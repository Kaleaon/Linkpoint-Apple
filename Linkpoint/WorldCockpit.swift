// WorldCockpit.swift — Mirror cycle 347 (STAGED, not landed)
//
// The W5 half of the WorldScreen rework from Android `a60b1d1c`
// ("feat(viewer): add new UI layout packs and movement preferences",
// v2.0.0.106), remote Android head `d7557524`, `WorldScreen.kt`
// (blob `005e1121…`, 2,179 lines, re-pinned fresh this cycle):
// the Compact Essentials Cockpit — top row of 4 calm essentials
// (Voice, Quick, AO, Tools) + XR Recenter/Exit and contextual
// Stand/Beacon pills, with the Zen toggle standing alone TopEnd.
//
// Android pins (WorldScreen.kt, verified this cycle):
// - Essentials row (:1126–1223): Voice pill, `world_quick_prefs_chip`
//   ("Quick", Tune icon), `world_ao_chip` (label `AO · <slot
//   shortLabel>` when enabled else `AO`, DirectionsRun icon),
//   `world_tools_menu_chip` ("Tools", Apps icon); XR pills
//   (`world_xr_recenter_chip` / `world_xr_exit_chip`) only while
//   stereo is on; Stand (`world_stand_up_chip`) only while seated;
//   Beacon (`world_clear_beacon_chip`) only while a beacon is
//   active. Every chip `defaultMinSize(minHeight = 48.dp)`.
// - Tools chip active = `secondaryToolActive`: TOOLS_MENU /
//   PHOTOTOOLS / AREA_SEARCH / GESTURES / RLVA_AUDIT / DIAGNOSTICS
//   open, OR quick-touch on, OR RLVa restrictions present, OR a
//   render-filter override active.
// - Tapping a chip toggles its tool (tap while open closes it);
//   every tap clears `selectedPick` first.
// - Zen toggle (:1236–1251): TopEnd, 8 dp padding, 48 dp min,
//   `world_zen_toggle`, Fullscreen / FullscreenExit icon by state.
//
// iOS parameters (D347-1…D347-4, see LANDING-NOTE.md §6):
// - No world viewport exists yet: this file is the cockpit MODEL +
//   the row/toggle VIEWS, specified against the future world
//   viewport. Nothing here is mounted; the future world view owns
//   placement (safe areas / notch) and feeds the state.
// - The 4-new-packs NavChrome geometry (ThemedToolChrome /
//   WorldChatBar-geometry / AdaptiveSplitCockpit) is NOT this
//   piece — only the cockpit row + Zen toggle from W5 belong here.
// - Touch-first, single-window phone/tablet: the row scrolls
//   horizontally (Android's `horizontalScroll` Row); chips are
//   48 pt min height; SF Symbols stand in for the Material icons
//   (tune / figure.run / squares / fullscreen — documented in
//   the view, never a Material copy).
// - The AO chip reads its slot label from the state the world view
//   feeds it (from staged-339 `AoHost.runtime.detectedSlot.
//   shortLabel` once 339 lands); this file takes the plain string
//   so it does not hard-depend on the 339 file. The drawers the
//   chips mount live in `WorldDrawerMounts.swift` (W8).
// - Voice opens the voice controls through a host callback: iOS
//   has no voice-mixer panel yet (cycle 69 staged the engine),
//   so the pill is present with its open action wired to the
//   host, never to a faked panel.

import SwiftUI

// MARK: - Canonical HUD SF Symbols

/// Shared SF Symbol assignments across 3D HUD controls and map views so zoom,
/// search, camera, and movement-style toggles stay distinct and consistent.
enum WorldHudSymbols {
    static let zoomOut = LinkpointIcons.Action.zoomOut.systemName
    static let zoomIn = LinkpointIcons.Action.zoomIn.systemName
    static let search = LinkpointIcons.Action.search.systemName
    static let camera = LinkpointIcons.Media.video.systemName
    static let switchToDPad = LinkpointIcons.World.controlCamera.systemName
    static let switchToJoystick = LinkpointIcons.System.gamepad.systemName

    /// Core HUD action symbols that must remain mutually distinct.
    static let distinctCoreSymbols: [String] = [
        zoomOut,
        zoomIn,
        search,
        camera,
        switchToDPad,
        switchToJoystick,
    ]
}

// MARK: - Tools the cockpit can open (W5 + W8)

/// The world tools the cockpit row opens. Android's
/// `ActiveWorldTool` has 11 cases; iOS mounts THREE this cycle
/// (W8): Quick-Prefs (staged-344 `QuickPrefsView`), AO
/// (staged-339 `WorldAoDrawer`), and the TOOLS_MENU drawer
/// (this cycle, `WorldToolsMenu`). The other Android tools
/// (Photo, Gestures, Search, Camera, Quick-Touch, RLVa, Inspect
/// 3D) are TOOLS_MENU ITEMS (`WorldToolsMenuItem`), not cockpit
/// tools — they open through the menu, and their panels are
/// future pieces owned by their own cycles. Do not add them here.
enum WorldCockpitTool: Equatable {
    case none
    case toolsMenu
    case quickPrefs
    case ao
    case eepEditor
    case places
    case animationExplorer
    case scriptDebug
    case beacons
}

// MARK: - State (pure, testable)

/// The cockpit's whole input surface, as one struct. The future
/// world view feeds it from the bridge / staged-339 `AoHost` /
/// renderer; until then every field has an honest default and the
/// row renders the at-rest cockpit (Quick / AO / Tools + Voice,
/// no pills). No field is invented: a feed that does not exist
/// yet reads as its default here (see the per-field notes).
struct WorldCockpitState: Equatable {
    /// Which drawer is open, if any. `.none` = cockpit only.
    var activeTool: WorldCockpitTool = .none
    /// Zen 3D mode (Android `zenMode` — a WorldScreen-local
    /// view-mode toggle; the world view owns it).
    var zenMode: Bool = false
    /// Stereo/XR preview on (Android `stereoEnabled`). False
    /// until the XR leg owns the flag — the XR pills hide.
    var stereoEnabled: Bool = false
    /// Avatar seated (Android `isSeated`). False until the
    /// seated feed lands — the Stand pill hides.
    var isSeated: Bool = false
    /// A beacon is active (Android `activeBeacon != null`).
    /// False until the beacon surface lands — the pill hides.
    var hasActiveBeacon: Bool = false
    /// AO enabled (Android `aoRuntime.enabled`, staged-339
    /// `AoHost.runtime.enabled` once 339 lands).
    var aoEnabled: Bool = false
    /// Detected AO slot short label (Android
    /// `aoRuntime.detectedSlot.shortLabel`, staged-339
    /// `AoHost.runtime.detectedSlot.shortLabel`). Empty until
    /// the AO host feeds it; the chip falls back to "AO".
    var aoSlotShortLabel: String = ""
    /// Voice mixer active (Android `VoiceCockpitPill` state).
    /// False until the voice leg feeds it.
    var voiceActive: Bool = false
    /// Quick-Touch on (Android `quickTouch`). False until the
    /// quick-touch verb lands (`setQuickTouchEnabled` is a
    /// base gap; the chip still toggles through the host).
    var quickTouchEnabled: Bool = false
    /// RLVa on (Android `rlvaEnabled`). False until the RLVa
    /// leg feeds it — the RLVa menu chip hides.
    var rlvaEnabled: Bool = false
    /// RLVa restriction count (Android
    /// `rlvaRestrictions.size`). 0 until the RLVa leg feeds it.
    var rlvaRestrictionCount: Int = 0
    /// Whether RLVa currently permits environment editing (`canSetEnvironment`).
    var rlvaCanSetEnvironment: Bool = true
    /// Whether the viewer is currently connected to a region.
    var isConnected: Bool = false
    /// Developer mode (Android `developerMode`). False until
    /// a developer-mode setting lands — Inspect 3D hides.
    var developerMode: Bool = false
    /// A render-filter override is active (Android
    /// `renderFilterState.hasActiveOverrides`). True when Highlight
    /// Transparent or any Beacon category is active.
    var hasActiveRenderFilterOverrides: Bool = false
    /// Highlight Transparent debug overlay is active.
    var highlightTransparentEnabled: Bool = false
    /// Diagnostic pick mode on (Android `diagnosticPickMode`).
    /// False until the diagnostics leg feeds it.
    var diagnosticPickMode: Bool = false
    /// Camera mode label for the TOOLS_MENU Camera chip
    /// (Android `camModeLabel`, e.g. "Orbit"). "Orbit" until
    /// the camera rig feeds it.
    var cameraModeLabel: String = "Orbit"
    /// Build Studio inspector availability for WorldToolsMenu.
    /// Defaults to false so at-rest cockpit tests stay unchanged;
    /// `WorldViewportHostController` enables it when attached.
    var buildStudioAvailable: Bool = false
    /// Poser panel availability for WorldToolsMenu.
    /// Defaults to false so at-rest cockpit tests stay unchanged;
    /// `WorldViewportHostController` enables it when attached.
    var poserAvailable: Bool = false
    /// Built-in Pose Stand availability for WorldToolsMenu.
    /// Defaults to false so at-rest cockpit tests stay unchanged;
    /// `WorldViewportHostController` enables it when attached.
    var poseStandAvailable: Bool = false
    /// Whether built-in Pose Stand mode is currently active.
    var poseStandActive: Bool = false
    /// Docked Outfit Lookbook availability for WorldToolsMenu.
    /// Defaults to false so at-rest cockpit tests stay unchanged;
    /// `WorldViewportHostController` enables it when attached.
    var outfitsAvailable: Bool = false
    /// Avatar Health modal sheet availability for WorldToolsMenu.
    /// Defaults to false so at-rest cockpit tests stay unchanged;
    /// `WorldViewportHostController` enables it when attached.
    var avatarHealthAvailable: Bool = false
    /// Docked Animation Explorer availability for WorldToolsMenu.
    /// Defaults to false so at-rest cockpit tests stay unchanged;
    /// `WorldViewportHostController` enables it when attached.
    var animationExplorerAvailable: Bool = false
    /// Docked Script Debug console availability for WorldToolsMenu
    /// (cycle 1108). Defaults false; host enables when attached.
    var scriptDebugAvailable: Bool = false
    /// Visual Lens availability for WorldToolsMenu.
    /// Defaults to false so at-rest cockpit tests stay unchanged;
    /// `WorldViewportHostController` enables it when attached.
    var visualLensAvailable: Bool = false
    /// Sound Explorer modal sheet availability for WorldToolsMenu.
    /// Defaults to false so at-rest cockpit tests stay unchanged;
    /// `WorldViewportHostController` enables it when attached.
    var soundExplorerAvailable: Bool = false
    /// MCP Agent control center availability for WorldToolsMenu.
    /// Defaults to false so at-rest cockpit tests stay unchanged.
    var mcpAgentAvailable: Bool = false
    /// Whether the native MCP bridge is currently running or starting.
    var mcpRunning: Bool = false
    /// Whether the MCP emergency kill switch is engaged.
    var mcpKillSwitchEngaged: Bool = false

    /// Projects live cockpit flags into `WorldToolsVisibility` for
    /// `WorldToolsSheetModel.visibleItems(_:)`.
    var worldToolsVisibility: WorldToolsVisibility {
        WorldToolsVisibility(
            poserEnabled: poserAvailable,
            minimapVisible: false,
            aoEnabled: aoEnabled,
            aoSlotShortLabel: aoSlotShortLabel.isEmpty ? nil : aoSlotShortLabel,
            statsVisible: false,
            developerMode: developerMode,
            rlvaEnabled: rlvaEnabled,
            rlvaRestrictionCount: rlvaRestrictionCount,
            lovenseEnabled: false,
            lovensePanicStopped: false,
            mcpRunning: mcpRunning,
            mcpKillSwitchEngaged: mcpKillSwitchEngaged
        )
    }

    /// The AO chip label, verbatim from Android: `AO ·
    /// <slot shortLabel>` while enabled, else `AO`.
    var aoChipLabel: String {
        aoEnabled && !aoSlotShortLabel.isEmpty ? "AO · \(aoSlotShortLabel)" : "AO"
    }

    /// The Tools chip active rule, verbatim from Android's
    /// `secondaryToolActive` — reduced to the tools iOS mounts:
    /// the TOOLS_MENU drawer open, quick-touch on, RLVa
    /// restrictions present, or a render-filter override
    /// active. (Android's PHOTOTOOLS / AREA_SEARCH / GESTURES /
    /// RLVA_AUDIT / DIAGNOSTICS cases have no iOS `activeTool`
    /// case yet; when their panels land, their cases join
    /// `WorldCockpitTool` and this rule gains them back.)
    /// Whether the EEP Environment Studio may be opened or remain open
    /// (requires an active connection and no RLVa environment restriction).
    var canOpenEepEditor: Bool {
        EepEditorSessionState.canOpenEepEditor(
            isConnected: isConnected,
            rlvaEnabled: rlvaEnabled,
            rlvaCanSetEnvironment: rlvaCanSetEnvironment
        )
    }

    var toolsChipActive: Bool {
        activeTool == .toolsMenu
            || activeTool == .eepEditor
            || activeTool == .animationExplorer
            || activeTool == .scriptDebug
            || quickTouchEnabled
            || (rlvaEnabled && rlvaRestrictionCount > 0)
            || hasActiveRenderFilterOverrides
    }

    var xrPillsVisible: Bool { stereoEnabled }
    var standPillVisible: Bool { isSeated }
    var beaconPillVisible: Bool { hasActiveBeacon }

    /// Tap a cockpit chip: open its tool, or close it if it is
    /// already open (Android toggles `activeTool` on every tap).
    /// Opening a tool also clears any selected pick — the world
    /// view owns the pick and clears it alongside this call.
    mutating func toggleTool(_ tool: WorldCockpitTool) {
        activeTool = (activeTool == tool) ? .none : tool
    }

    /// Close whatever drawer is open.
    mutating func closeTool() {
        activeTool = .none
    }

    /// Closes the EEP Environment Studio drawer when disconnected or blocked by RLVa.
    mutating func closeEepEditorIfRestricted() {
        if activeTool == .eepEditor && !canOpenEepEditor {
            activeTool = .none
        }
    }

    mutating func toggleZen() {
        zenMode.toggle()
    }
}

// MARK: - Chip

/// One cockpit chip: 48 pt min height, bordered, tinted while
/// active — now the shared `ThemedHudChip` itself (cycle 348,
/// `ThemedToolChrome.swift`), not a local lookalike. The
/// `accessibilityIdentifier` carries the Android testTag
/// verbatim so the UI tests address the same names.
struct WorldCockpitChip: View {
    var label: String
    var systemImage: String
    var active: Bool = false
    var accessibilityId: String
    var accessibilityValue: String?
    var onTap: () -> Void

    var body: some View {
        ThemedHudChip(
            label: label,
            systemImage: systemImage,
            active: active,
            accessibilityId: accessibilityId,
            accessibilityValue: accessibilityValue,
            onTap: onTap
        )
        // The 48 pt cockpit floor stays at the CALL SITE:
        // `ThemedHudChip` itself is 36 pt min (Android's
        // `defaultMinSize(minHeight = 36.dp)`); the cockpit
        // chips carry Android's 48 dp call-site floor.
        .frame(minHeight: 48)
    }
}

// MARK: - Essentials row (W5)

/// The Compact Essentials Cockpit row (W5): Voice, Quick, AO,
/// Tools + the XR / Stand / Beacon pills, in Android's order.
/// Horizontally scrolling, 6 pt spacing (Android
/// `Arrangement.spacedBy(6.dp)`). The host supplies the state
/// binding and the actions; the row itself owns no session.
struct WorldEssentialsCockpit: View {
    @Environment(\.linkpointTheme) private var theme
    @Binding var state: WorldCockpitState

    /// Optional accessibility-focus binding from the host viewport so closing
    /// a non-modal HUD drawer restores VoiceOver focus to its trigger chip.
    var focusedTriggerId: AccessibilityFocusState<String?>.Binding?

    /// Open the voice controls (`VoiceMixerView`). When nil on iOS,
    /// tapping the Voice chip presents `VoiceMixerView` directly.
    var onOpenVoiceControls: (() -> Void)?
    /// Recenter the XR rig (Android `xrManager.recenter()`).
    /// Host callback — no XR rig verb on iOS yet.
    var onRecenterXR: () -> Void = {}
    /// Leave stereo preview (Android
    /// `host.setStereoPreviewEnabled(false)`). Host callback —
    /// no stereo flag on iOS yet.
    var onExitStereo: () -> Void = {}
    /// Stand up (Android `host.session.standUp()`). The world
    /// view wires this to `SessionBridge.standUp()` (live).
    var onStandUp: () -> Void = {}
    /// Clear the active beacon (Android
    /// `host.setActiveBeacon(null)`). Host callback — no beacon
    /// verb on iOS yet.
    var onClearBeacon: () -> Void = {}

    #if canImport(UIKit)
        @State private var showingVoiceMixer = false
    #endif

    var body: some View {
        cockpitRow
        #if canImport(UIKit)
            .sheet(isPresented: $showingVoiceMixer) {
                VoiceMixerView()
            }
        #endif
    }

    private var cockpitRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                WorldCockpitChip(
                    label: "Voice",
                    systemImage: LinkpointIcons.Media.voiceMic.systemName,
                    active: state.voiceActive,
                    accessibilityId: "world_voice_chip",
                    onTap: {
                        if let onOpenVoiceControls {
                            onOpenVoiceControls()
                        } else {
                            #if canImport(UIKit)
                                showingVoiceMixer = true
                            #endif
                        }
                    }
                )
                WorldCockpitChip(
                    label: "Quick",
                    systemImage: LinkpointIcons.System.slidersHorizontal.systemName,
                    active: state.activeTool == .quickPrefs,
                    accessibilityId: "world_quick_prefs_chip",
                    onTap: { state.toggleTool(.quickPrefs) }
                )
                .optionalAccessibilityFocused(focusedTriggerId, equals: "world_quick_prefs_chip")
                WorldCockpitChip(
                    label: state.aoChipLabel,
                    systemImage: LinkpointIcons.Avatar.walk.systemName,
                    active: state.aoEnabled || state.activeTool == .ao,
                    accessibilityId: "world_ao_chip",
                    onTap: { state.toggleTool(.ao) }
                )
                .optionalAccessibilityFocused(focusedTriggerId, equals: "world_ao_chip")
                WorldCockpitChip(
                    label: "Places",
                    systemImage: LinkpointIcons.World.landmarkPin.systemName,
                    active: state.activeTool == .places,
                    accessibilityId: "world_places_chip",
                    onTap: { state.toggleTool(.places) }
                )
                .optionalAccessibilityFocused(focusedTriggerId, equals: "world_places_chip")
                WorldCockpitChip(
                    label: "Tools",
                    systemImage: LinkpointIcons.Nav.tilesGrid.systemName,
                    active: state.toolsChipActive,
                    accessibilityId: "world_tools_menu_chip",
                    onTap: { state.toggleTool(.toolsMenu) }
                )
                .optionalAccessibilityFocused(focusedTriggerId, equals: "world_tools_menu_chip")
                if state.xrPillsVisible {
                    WorldCockpitChip(
                        label: "Recenter XR",
                        systemImage: LinkpointIcons.Status.loading.systemName,
                        active: true,
                        accessibilityId: "world_xr_recenter_chip",
                        onTap: onRecenterXR
                    )
                    WorldCockpitChip(
                        label: "Exit Stereo",
                        systemImage: LinkpointIcons.Action.close.systemName,
                        active: false,
                        accessibilityId: "world_xr_exit_chip",
                        onTap: onExitStereo
                    )
                }
                if state.standPillVisible {
                    WorldCockpitChip(
                        label: "Stand",
                        systemImage: LinkpointIcons.Avatar.sitTarget.systemName,
                        active: true,
                        accessibilityId: "world_stand_up_chip",
                        onTap: onStandUp
                    )
                }
                if state.beaconPillVisible {
                    WorldCockpitChip(
                        label: "Beacon",
                        systemImage: LinkpointIcons.World.landmarkUnavailable.systemName,
                        active: true,
                        accessibilityId: "world_clear_beacon_chip",
                        onTap: onClearBeacon
                    )
                }
            }
        }
        .tint(theme.scheme.primary.color)
    }
}

// MARK: - Zen toggle (W5, TopEnd, stands alone)

/// The 1-tap Zen 3D toggle, alone in the TopEnd corner
/// (Android :1236–1251): 48 pt min, `world_zen_toggle`,
/// Fullscreen / FullscreenExit by state. The world view places
/// it TopEnd with 8 pt padding; this view is the button only.
struct WorldZenToggle: View {
    @Environment(\.linkpointTheme) private var theme
    @Binding var zenMode: Bool
    var onToggleZen: () -> Void = {}

    var body: some View {
        ThemedHudIconButton(
            systemImage: zenMode
                ? LinkpointIcons.Layout.fullscreenExit.systemName
                : LinkpointIcons.Layout.fullscreen.systemName,
            accessibilityLabel: zenMode ? "Exit Zen 3D mode" : "Enter Zen 3D mode",
            accessibilityId: "world_zen_toggle",
            active: zenMode,
            selected: zenMode,
            iconSize: 20,
            onTap: {
                zenMode.toggle()
                onToggleZen()
            }
        )
        .tint(theme.scheme.primary.color)
    }
}

// MARK: - Viewport lifecycle state

/// Lifecycle state of the 3D Metal viewport host engine attachment.
/// Replaces ambiguous `engine == nil` checks so the UI can distinguish
/// between initial startup, a live renderer, and a recoverable init failure.
enum ViewportLifecycleState: Equatable {
    case initializing
    case ready
    case failed(String)

    /// True when the viewport is actively starting up or retrying engine creation.
    var isInitializing: Bool {
        if case .initializing = self { return true }
        return false
    }

    /// True when a render engine is attached and ready to draw.
    var isReady: Bool {
        if case .ready = self { return true }
        return false
    }

    /// The failure reason when in `.failed`, or `nil` otherwise.
    var failureMessage: String? {
        if case .failed(let message) = self { return message }
        return nil
    }

    /// Whether `attachIfNeeded` has already reached a terminal state (`.ready` or `.failed`)
    /// and should not automatically re-run without an explicit retry.
    var isResolved: Bool {
        switch self {
        case .initializing:
            return false
        case .ready, .failed:
            return true
        }
    }

    /// Transitions to `.ready` when engine creation succeeds.
    mutating func markReady() {
        self = .ready
    }

    /// Transitions to `.failed` with a non-empty fallback reason when engine creation fails.
    mutating func markFailed(_ message: String) {
        let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
        self = .failed(trimmed.isEmpty ? "Unable to initialize the Metal 3D viewport." : trimmed)
    }

    /// Resets the lifecycle back to `.initializing` for an explicit retry or detach.
    mutating func resetForRetry() {
        self = .initializing
    }
}

private extension View {
    @ViewBuilder
    func optionalAccessibilityFocused(
        _ binding: AccessibilityFocusState<String?>.Binding?,
        equals value: String?
    ) -> some View {
        if let binding {
            accessibilityFocused(binding, equals: value)
        } else {
            self
        }
    }
}

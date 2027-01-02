// WorldDrawerMounts.swift — Mirror cycle 347 (STAGED, not landed)
//
// The W8 drawer mounts from Android `a60b1d1c`
// ("feat(viewer): add new UI layout packs and movement preferences",
// v2.0.0.106), remote Android head `d7557524`, `WorldScreen.kt`
// (blob `005e1121…`, re-pinned fresh this cycle, :1801–1830):
// QUICK_PREFS → `QuickPrefsDrawer`, AO → `WorldAoDrawer` (both
// TopStart, top 112 dp, max 420 dp); TOOLS_MENU → `ThemedToolPanel`
// ("World Tools", TopStart, top 112 dp, max 380 dp). Drawers mount
// only while no object pick is open (`if (pick == null)`).
//
// Android pins (verified this cycle):
// - QUICK_PREFS drawer: `QuickPrefsDrawer(host, cameraRig,
//   isFlying, onToggleFly, onCameraChanged, onClose)`.
// - AO drawer: `WorldAoDrawer(host, onClose)`.
// - TOOLS_MENU panel: `ThemedToolPanel(title = "World Tools",
//   subtitle = "Photo, Gestures, Search, Camera & Tap Mode",
//   onClose)` with the FlowRow of chips inside.
// - Geometry: `.align(TopStart).padding(top = 112.dp, start =
//   10.dp, end = 10.dp, bottom = hudBottomClearance).widthIn(max
//   = 420.dp)` for the drawers, `max = 380.dp` for the tools
//   panel. `hudBottomClearance` is 70 dp while the chat bar is
//   visible, 16 dp when hidden.
//
// iOS parameters (D347-17…D347-19, see LANDING-NOTE.md §6):
// - No world viewport exists yet: this mount is specified
//   against the future world viewport. The future world view
//   places it TopStart and feeds it the cockpit state + the
//   staged-339 `AoHost`. Nothing here is mounted.
// - The drawers are NOT re-landed here: QUICK_PREFS mounts the
//   staged-344 `QuickPrefsView` (no init params —
//   `@EnvironmentObject` bridge) and AO mounts the staged-339
//   `WorldAoDrawer(host:)` (its `AoHost` is a required input —
//   the mount does not fake an AO host, and it does not
//   present while `aoHost` is absent because the world view
//   cannot construct this mount without one). Landing order
//   338 → … → 344 → 346 → 347 puts both drawers in the tree
//   before this mount lands.
// - Geometry is points, not dp (1 pt == 1 dp at @1x; the
//   numbers transfer verbatim). The host owns the TopStart
//   alignment and the safe-area insets; this view is the
//   switch + the width/padding shell only.
// - The pick gate is kept: while an object pick is open the
//   mount renders nothing (Android `if (pick == null)`).

import SwiftUI

// MARK: - Drawer geometry (W8, verbatim from Android)

/// The drawer/panel geometry for the world HUD, in points.
/// Android's dp numbers transfer verbatim (1 pt == 1 dp).
enum WorldDrawerGeometry {
    /// Top offset for every world drawer/panel (Android
    /// `padding(top = 112.dp)`).
    static let drawerTopOffset: CGFloat = 112
    /// Max width for the Quick-Prefs + AO drawers (Android
    /// `widthIn(max = 420.dp)`).
    static let drawerMaxWidth: CGFloat = 420
    /// Max width for the World Tools panel (Android
    /// `widthIn(max = 380.dp)`).
    static let toolsMaxWidth: CGFloat = 380
    /// Horizontal inset for every drawer/panel (Android
    /// `padding(start = 10.dp, end = 10.dp)`).
    static let horizontalInset: CGFloat = 10
    /// Bottom clearance while the chat bar is visible
    /// (Android `hudBottomClearance` = 70 dp).
    static let bottomClearanceWithChatBar: CGFloat = 70
    /// Bottom clearance while the chat bar is hidden
    /// (Android `hudBottomClearance` = 16 dp).
    static let bottomClearanceWithoutChatBar: CGFloat = 16
    /// Movement-pad padding (Android: 16 dp → 12 dp in the
    /// rework, `WorldScreen.kt` :1300).
    static let movementPadPadding: CGFloat = 12
    /// Top offset for trailing-edge EEP Environment Studio drawer (Android `top = 60.dp`).
    static let eepDrawerTopOffset: CGFloat = 60
    /// Max width for trailing-edge EEP Environment Studio drawer (Android `widthIn(max = 400.dp)`).
    static let eepDrawerMaxWidth: CGFloat = 400
}

#if !SWIFT_PACKAGE && canImport(SwiftUI)

    // MARK: - The mount (W8)

    /// The W8 drawer mount: switches on the cockpit's `activeTool`
    /// and mounts the staged drawers — Quick-Prefs (344), AO
    /// (339), World Tools (this cycle). The world view places this
    /// TopStart; the shell (padding + max width) is here so the
    /// geometry is pinned in one place and tested in one place.
    /// Renders nothing while an object pick is open.
    struct WorldDrawerMount: View {
        @Environment(VoiceStore.self) private var voiceStore
        @Environment(\.linkpointTheme) private var theme
        @Binding var cockpit: WorldCockpitState

        /// The app-level D261 client-side AO store + session adapter
        /// (wired from `LinkpointApp`'s `@StateObject` instances).
        var aoStore: ClientAoStore
        var aoAdapter: ClientAoSessionAdapter
        /// Optional world input controller so text fields inside drawers
        /// (such as `PlacesDrawerView`) suppress WASD movement while focused.
        var worldInput: WorldInputController?

        /// An object pick is open (Android `pick != null`): drawers
        /// stay hidden while picking.
        var isPickOpen: Bool = false
        /// Bottom clearance: 70 pt while the chat bar is visible,
        /// 16 pt when hidden.
        var bottomClearance: CGFloat = WorldDrawerGeometry.bottomClearanceWithChatBar

        /// Capability filter forwarded to `WorldToolsMenu`.
        var supportedItems: Set<WorldToolsMenuItem> = Set(WorldToolsMenuItem.allCases)

        /// A TOOLS_MENU chip was tapped (Photo / Gestures / Search
        /// / RLVa / Inspect 3D). Forwarded to the host — see
        /// `WorldToolsMenu`.
        var onSelectToolItem: (WorldToolsMenuItem) -> Void = { _ in }
        /// Camera chip tapped: cycle the rig mode. Host callback.
        var onCycleCameraMode: () -> Void = {}
        /// Quick-Touch chip tapped. Host callback.
        var onToggleQuickTouch: () -> Void = {}
        /// Host-confirmed PiP setting state for the World Tools chip.
        var pictureInPictureEnabled: Bool = false
        /// PiP chip tapped. Host callback.
        var onTogglePictureInPicture: () -> Void = {}
        /// Whether the World stats HUD is currently visible.
        var renderStatsVisible: Bool = false
        /// Optional Stats chip callback (`RenderStatsHudPolicy`).
        var onToggleRenderStats: (() -> Void)?
        /// Optional dedicated Build Studio callback; when nil, `.buildStudio`
        /// taps fall through to `onSelectToolItem`.
        var onOpenBuildStudio: (() -> Void)?
        /// Optional callback invoked when `NonModalPanelFocusPolicy` transfers
        /// or restores accessibility focus for a HUD drawer.
        var onFocusAction: ((NonModalPanelFocusPolicy.Action) -> Void)?

        var body: some View {
            Group {
                if !isPickOpen {
                    switch cockpit.activeTool {
                    case .quickPrefs:
                        QuickPrefsView()
                            .linkpointScreenSurface()
                            .linkpointCornerClip(.large)
                            .frame(maxWidth: WorldDrawerGeometry.drawerMaxWidth)
                            .linkpointOverlayPane(.quickPrefs)
                            .linkpointNonModalPanelFocus(
                                panelId: "world_drawer_quick_prefs",
                                focusKey: "quickPrefs",
                                restoreElementId: "world_quick_prefs_chip",
                                restoreTargetPresent: !cockpit.zenMode,
                                onFocusAction: onFocusAction
                            )
                    case .ao:
                        ClientAoSettingsView(store: aoStore, adapter: aoAdapter)
                            .linkpointScreenSurface()
                            .linkpointCornerClip(.large)
                            .frame(maxWidth: WorldDrawerGeometry.drawerMaxWidth)
                            .linkpointOverlayPane(.ao)
                            .linkpointNonModalPanelFocus(
                                panelId: "world_drawer_ao",
                                focusKey: "ao",
                                restoreElementId: "world_ao_chip",
                                restoreTargetPresent: !cockpit.zenMode,
                                onFocusAction: onFocusAction
                            )
                    case .toolsMenu:
                        WorldToolsMenu(
                            cockpit: cockpit,
                            supportedItems: supportedItems,
                            onSelectItem: { item in
                                if item == .buildStudio, let onOpenBuildStudio {
                                    cockpit.closeTool()
                                    onOpenBuildStudio()
                                } else {
                                    onSelectToolItem(item)
                                }
                            },
                            onCycleCameraMode: onCycleCameraMode,
                            onToggleQuickTouch: onToggleQuickTouch,
                            pictureInPictureEnabled: pictureInPictureEnabled,
                            onTogglePictureInPicture: onTogglePictureInPicture,
                            renderStatsVisible: renderStatsVisible,
                            onToggleRenderStats: onToggleRenderStats,
                            onClose: {
                                // Exactly one drawer-close cue, zero
                                // button-tap (cycle 667 invariant).
                                for cue in UiInteractionCuePolicy
                                    .drawerCloseCues(owner: .drawer) {
                                    UiInteractionCuePlayer.shared.play(
                                        cue,
                                        settings: voiceStore
                                            .soundAudioSettings
                                    )
                                }
                                cockpit.closeTool()
                            }
                        )
                        .frame(maxWidth: WorldDrawerGeometry.toolsMaxWidth)
                        .linkpointOverlayPane(.toolsMenu)
                        .linkpointNonModalPanelFocus(
                            panelId: "world_drawer_tools_menu",
                            focusKey: "toolsMenu",
                            restoreElementId: "world_tools_menu_chip",
                            restoreTargetPresent: !cockpit.zenMode,
                            onFocusAction: onFocusAction
                        )
                    case .places:
                        PlacesDrawerView(
                            worldInput: worldInput,
                            onClose: {
                                // Exactly one drawer-close cue, zero
                                // button-tap (cycle 667 / PR #1083 invariant).
                                for cue in UiInteractionCuePolicy
                                    .drawerCloseCues(owner: .drawer) {
                                    UiInteractionCuePlayer.shared.play(
                                        cue,
                                        settings: voiceStore
                                            .soundAudioSettings
                                    )
                                }
                                cockpit.closeTool()
                            }
                        )
                        .frame(maxWidth: WorldDrawerGeometry.drawerMaxWidth)
                        .linkpointOverlayPane(.places)
                        .linkpointNonModalPanelFocus(
                            panelId: "world_drawer_places",
                            focusKey: "places",
                            restoreElementId: "world_places_chip",
                            restoreTargetPresent: !cockpit.zenMode,
                            onFocusAction: onFocusAction
                        )
                    case .scriptDebug:
                        // Cycle 1108: script-debug docked host. Non-modal
                        // over the live scene (s2013 classification);
                        // console visibility follows mount/disappear.
                        ScriptDebugConsoleView(
                            embeddedInNavigationStack: true,
                            onClose: {
                                for cue in UiInteractionCuePolicy
                                    .drawerCloseCues(owner: .drawer) {
                                    UiInteractionCuePlayer.shared.play(
                                        cue,
                                        settings: voiceStore
                                            .soundAudioSettings
                                    )
                                }
                                cockpit.closeTool()
                            }
                        )
                        .linkpointScreenSurface()
                        .linkpointCornerClip(.large)
                        .frame(maxWidth: WorldDrawerGeometry.drawerMaxWidth)
                        .linkpointOverlayPane(.scriptDebug)
                        .linkpointNonModalPanelFocus(
                            panelId: "world_drawer_script_debug",
                            focusKey: "scriptDebug",
                            restoreElementId: "world_script_debug_chip",
                            restoreTargetPresent: !cockpit.zenMode,
                            onFocusAction: onFocusAction
                        )
                    case .beacons:
                        BeaconsPanelView(
                            onClose: {
                                for cue in UiInteractionCuePolicy
                                    .drawerCloseCues(owner: .drawer) {
                                    UiInteractionCuePlayer.shared.play(
                                        cue,
                                        settings: voiceStore
                                            .soundAudioSettings
                                    )
                                }
                                cockpit.closeTool()
                            }
                        )
                        .frame(maxWidth: WorldDrawerGeometry.toolsMaxWidth)
                        .linkpointOverlayPane(.toolsMenu)
                        .linkpointNonModalPanelFocus(
                            panelId: "world_drawer_beacons",
                            focusKey: "beacons",
                            restoreElementId: "world_beacons_chip",
                            restoreTargetPresent: !cockpit.zenMode,
                            onFocusAction: onFocusAction
                        )
                    case .eepEditor, .animationExplorer, .none:
                        EmptyView()
                    }
                }
            }
            .padding(.top, WorldDrawerGeometry.drawerTopOffset)
            .linkpointPadding(.horizontal, .regular)
            .padding(.bottom, max(bottomClearance, theme.spacing(.regular)))
        }
    }

    /// Trailing-edge non-blocking drawer mount for the EEP Environment Studio
    /// (`Alignment.topTrailing`, bounded to `WorldDrawerGeometry.eepDrawerMaxWidth`).
    /// Renders nothing while an object pick is open or when `cockpit.canOpenEepEditor` is false.
    struct WorldTrailingDrawerMount: View {
        @Environment(VoiceStore.self) private var voiceStore
        @Environment(\.linkpointTheme) private var theme
        @Binding var cockpit: WorldCockpitState
        @Binding var eepSession: EepEditorSessionState
        var worldInput: WorldInputController?
        var isPickOpen: Bool = false
        var bottomClearance: CGFloat = WorldDrawerGeometry.bottomClearanceWithChatBar
        var onPreviewLocal: (EepLocalPreviewPayload) -> Void = { _ in }
        var onRevert: () -> Void = {}
        var onApplyToGrid: (EepGridApplyScope, EepDraftState) -> Void = { _, _ in }
        var onSaveAsset: (EepDraftState) -> Void = { _ in }
        var onSaveLocalPreset: ((EepDraftState) -> Void)?
        var savedPresets: [EepPresetRecord] = []
        var onApplyPreset: (EepPresetRecord) -> Void = { _ in }
        var onDeletePreset: (EepPresetRecord) -> Void = { _ in }
        var onFocusAction: ((NonModalPanelFocusPolicy.Action) -> Void)?

        var body: some View {
            Group {
                if !isPickOpen && cockpit.activeTool == .eepEditor && cockpit.canOpenEepEditor {
                    EepEditorDrawerView(
                        sessionState: $eepSession,
                        worldInput: worldInput,
                        savedPresets: savedPresets,
                        onPreviewLocal: onPreviewLocal,
                        onRevert: onRevert,
                        onApplyToGrid: onApplyToGrid,
                        onSaveAsset: onSaveAsset,
                        onSaveLocalPreset: onSaveLocalPreset,
                        onApplyPreset: onApplyPreset,
                        onDeletePreset: onDeletePreset,
                        onClose: {
                            // Exactly one drawer-close cue, zero
                            // button-tap (cycle 667 invariant).
                            for cue in UiInteractionCuePolicy
                                .drawerCloseCues(owner: .drawer) {
                                UiInteractionCuePlayer.shared.play(
                                    cue,
                                    settings: voiceStore
                                        .soundAudioSettings
                                )
                            }
                            cockpit.closeTool()
                        }
                    )
                    .frame(maxWidth: WorldDrawerGeometry.eepDrawerMaxWidth)
                    .linkpointOverlayPane(.eepEditor)
                    .linkpointNonModalPanelFocus(
                        panelId: "world_drawer_eep_editor",
                        focusKey: "eepEditor",
                        restoreElementId: "world_tools_menu_chip",
                        restoreTargetPresent: !cockpit.zenMode,
                        onFocusAction: onFocusAction
                    )
                }
            }
            .padding(.top, WorldDrawerGeometry.eepDrawerTopOffset)
            .linkpointPadding(.horizontal, .regular)
            .padding(.bottom, max(bottomClearance, theme.spacing(.regular)))
        }
    }
#endif

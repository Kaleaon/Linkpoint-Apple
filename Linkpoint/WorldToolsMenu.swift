// WorldToolsMenu.swift — Mirror cycle 347 (STAGED, not landed)
//
// The W5 TOOLS_MENU drawer from Android `a60b1d1c`
// ("feat(viewer): add new UI layout packs and movement preferences",
// v2.0.0.106), remote Android head `d7557524`, `WorldScreen.kt`
// (blob `005e1121…`, re-pinned fresh this cycle, :1960–2076):
// `ThemedToolPanel` "World Tools" — FlowRow of chips, TopStart,
// top 112 dp, max 380 dp, testTag `world_tools_drawer`.
//
// Android pins (verified this cycle):
// - Title "World Tools", subtitle "Photo, Gestures, Search,
//   Camera & Tap Mode", close sets `activeTool = NONE`.
// - Chips, in order: Photo (`world_phototools_chip`), Gestures
//   (`world_gestures_chip`), Search (`world_area_search_chip`),
//   Camera (`world_camera_mode_chip`, label `Camera:
//   <camModeLabel>`, active when the rig mode is not ORBIT),
//   Quick-Touch (`world_quick_touch_chip`, label "Quick-Touch"
//   when on else "Sheet Tap", toggles
//   `host.setQuickTouchEnabled(!quickTouch)`), RLVa
//   (`world_rlva_badge`, only when `rlvaEnabled`, label "RLVa"
//   or "RLVa (n)"), Inspect 3D (`world_inspect_3d_button`, only
//   when `developerMode && !diagnosticPickMode`).
// - Tapping a tool chip clears `selectedPick` and switches
//   `activeTool` to that tool (Photo → PHOTOTOOLS, Gestures →
//   GESTURES, Search → AREA_SEARCH, RLVa → RLVA_AUDIT, Inspect
//   3D → DIAGNOSTICS); Camera cycles the rig mode in place;
//   Quick-Touch toggles in place.
//
// iOS parameters (D347-6…D347-8, see LANDING-NOTE.md §6):
// - No world viewport exists yet: the menu is specified against
//   the future world viewport and is mounted by
//   `WorldDrawerMounts` (W8). Nothing here is mounted.
// - FlowRow → `LazyVGrid` with adaptive 120 pt columns: the
//   iOS wrapping-row translation (SwiftUI has no FlowRow). Chips
//   wrap; the panel never clips.
// - The tool panels the chips open (Photo, Gestures, Search,
//   RLVa, Inspect 3D) do NOT exist on iOS yet, so the menu does
//   NOT switch an `activeTool` for them: it reports the tap to
//   the host through `onSelectItem`, and the host opens the
//   panel when its cycle lands. A chip that opened nothing would
//   be a fake; a chip that reports to the host is the honest
//   staged shape (same pattern as the staged-339 AO drawer
//   mounting as a sheet off ConnectedView before the world
//   view existed). Quick-Touch and Camera act in place through
//   their callbacks, exactly as on Android.
// - Quick-Touch has no iOS verb yet (`setQuickTouchEnabled` is
//   a base gap): the toggle reports through `onToggleQuickTouch`
//   and the cockpit state flips only when the host confirms it.
//   The label follows the state, never the tap.

import SwiftUI

// MARK: - Menu items

/// One TOOLS_MENU chip. The `testTag` is the Android
/// `testTag` verbatim (carried as `accessibilityIdentifier`).
enum WorldToolsMenuItem: Hashable, CaseIterable {
    case photo
    case visualLens
    case eepEditor
    case gestures
    case search
    case camera
    case quickTouch
    case pictureInPicture
    case highlightTransparent
    case beacons
    case rlva
    case inspect3D
    case buildStudio
    case poser
    case poseStand
    case outfits
    case avatarHealth
    case animationExplorer
    case scriptDebug
    case soundExplorer
    case pathfinding
    case mcpAgent
    case mcpKillSwitch

    var moreDestination: MoreDestination? {
        switch self {
        case .gestures: return .gestures
        case .search: return .areaSearch
        case .mcpAgent: return .mcpAgent
        case .inspect3D: return .diagnostics
        default: return nil
        }
    }

    var testTag: String {
        switch self {
        case .photo: return "world_phototools_chip"
        case .visualLens: return "world_visual_lens_chip"
        case .eepEditor: return "world_eep_editor_chip"
        case .gestures: return "world_gestures_chip"
        case .search: return "world_area_search_chip"
        case .camera: return "world_camera_mode_chip"
        case .quickTouch: return "world_quick_touch_chip"
        case .pictureInPicture: return PictureInPictureWorldToolsPolicy.chipTestTag
        case .highlightTransparent: return "world_highlight_transparent_chip"
        case .beacons: return "world_beacons_chip"
        case .rlva: return "world_rlva_badge"
        case .inspect3D: return "world_inspect_3d_button"
        case .buildStudio: return "world_build_studio_chip"
        case .poser: return "world_poser_chip"
        case .poseStand: return "world_pose_stand_chip"
        case .outfits: return "world_outfits_chip"
        case .avatarHealth: return "world_avatar_health_chip"
        case .animationExplorer: return "world_animation_explorer_chip"
        case .scriptDebug: return "world_script_debug_chip"
        case .soundExplorer: return "world_sound_explorer_chip"
        case .pathfinding: return "world_pathfinding_chip"
        case .mcpAgent: return "world_mcp_agent_chip"
        case .mcpKillSwitch: return "world_mcp_kill_switch_chip"
        }
    }

    /// The fixed label. Camera and Quick-Touch labels are
    /// dynamic (mode / on-off) and live in the view.
    var label: String {
        switch self {
        case .photo: return "Photo"
        case .visualLens: return "Visual Lens"
        case .eepEditor: return "Environment"
        case .gestures: return "Gestures"
        case .search: return "Search"
        case .camera: return "Camera"
        case .quickTouch: return "Quick-Touch"
        case .pictureInPicture: return "PiP"
        case .highlightTransparent: return "Highlight Transparent"
        case .beacons: return "Beacons"
        case .rlva: return "RLVa"
        case .inspect3D: return "Inspect 3D"
        case .buildStudio: return "Build Studio"
        case .poser: return "Poser"
        case .poseStand: return "Pose Stand"
        case .outfits: return "Outfits"
        case .avatarHealth: return "Avatar Health"
        case .animationExplorer: return "Animation Explorer"
        case .scriptDebug: return "Script Debug"
        case .soundExplorer: return "Sound Explorer"
        case .pathfinding: return "Pathfinding"
        case .mcpAgent: return "MCP Agent"
        case .mcpKillSwitch: return "Kill Switch"
        }
    }

    /// Optional explanatory subtitle rendered under the chip label.
    var subtitle: String? {
        switch self {
        case .poser: return "Local preview"
        default: return nil
        }
    }

    var systemImage: String {
        switch self {
        case .photo: return "camera.fill"
        case .visualLens: return "viewfinder"
        case .eepEditor: return "sun.max.fill"
        case .gestures: return "hand.wave.fill"
        case .search: return WorldHudSymbols.search
        case .camera: return WorldHudSymbols.camera
        case .quickTouch: return "bolt.fill"
        case .pictureInPicture: return "pip.fill"
        case .highlightTransparent: return "eye.trianglebadge.exclamationmark"
        case .beacons: return "antenna.radiowaves.left.and.right"
        case .rlva: return "shield.fill"
        case .inspect3D: return "ant.fill"
        case .buildStudio: return "hammer.fill"
        case .poser: return "figure.stand"
        case .poseStand: return "figure.arms.open"
        case .outfits: return "tshirt.fill"
        case .avatarHealth: return "heart.text.square.fill"
        case .animationExplorer: return "figure.walk.motion"
        case .scriptDebug: return "terminal.fill"
        case .soundExplorer: return "speaker.wave.3.fill"
        case .pathfinding: return "point.topleft.down.curvedto.point.bottomright.up"
        case .mcpAgent: return "cpu"
        case .mcpKillSwitch: return "hand.raised.fill"
        }
    }
}

// MARK: - The menu

/// The "World Tools" drawer (W5): the panel the Tools chip
/// opens. Title + subtitle verbatim from Android, FlowRow of
/// chips, close button. Geometry lives in
/// `WorldDrawerGeometry` (top 112, max width 380); the host
/// (the W8 mount) positions the panel TopStart.
struct WorldToolsMenu: View {
    @Environment(\.locale) private var locale

    /// Items backed by live native iOS actions/sheets in `WorldViewportHostView`.
    static let hostSupportedItems: Set<WorldToolsMenuItem> = [
        .photo,
        .visualLens,
        .eepEditor,
        .gestures,
        .search,
        .camera,
        .quickTouch,
        .pictureInPicture,
        .highlightTransparent,
        .beacons,
        .rlva,
        .inspect3D,
        .buildStudio,
        .poser,
        .poseStand,
        .outfits,
        .avatarHealth,
        .animationExplorer,
        .scriptDebug,
        .soundExplorer,
        .pathfinding,
        .mcpAgent,
        .mcpKillSwitch,
    ]

    /// The cockpit state the menu reads: quick-touch, RLVa,
    /// developer mode, diagnostic pick mode, camera label.
    /// Read-only here — taps report out through the callbacks.
    var cockpit: WorldCockpitState

    /// Capability filter for items supported by the active host.
    /// Defaults to all items for backward compatibility.
    var supportedItems: Set<WorldToolsMenuItem> = Set(WorldToolsMenuItem.allCases)

    /// A tool chip was tapped (Photo / Gestures / Search /
    /// RLVa / Inspect 3D). The host opens the panel when its
    /// cycle lands; until then it records the request. The
    /// menu never opens a panel that does not exist.
    var onSelectItem: (WorldToolsMenuItem) -> Void = { _ in }
    /// Camera chip tapped: cycle the rig mode (Android
    /// `renderer.cameraRig.cycleMode()`). Host callback — no
    /// rig verb on iOS yet.
    var onCycleCameraMode: () -> Void = {}
    /// Quick-Touch chip tapped: toggle quick-touch (Android
    /// `host.setQuickTouchEnabled(!quickTouch)`). Host
    /// callback — no verb on iOS yet.
    var onToggleQuickTouch: () -> Void = {}
    /// Host-confirmed PiP setting state (Android 03008bcd chip
    /// label PiP / PiP - ON). Label follows this, never the tap.
    var pictureInPictureEnabled: Bool = false
    /// PiP chip tapped: host flips the persisted setting and
    /// re-syncs eligibility; placement only, gate unchanged.
    var onTogglePictureInPicture: () -> Void = {}
    /// Whether the World render/SimStats HUD is currently visible
    /// (`show_render_stats || performance_monitor_enabled`).
    var renderStatsVisible: Bool = false
    /// Optional Stats chip callback (`RenderStatsHudPolicy.toggleChipIdentifier`).
    var onToggleRenderStats: (() -> Void)?
    /// Close the menu (Android: `activeTool = NONE`).
    var onClose: () -> Void = {}

    /// The visible chips, in Android's order, with the
    /// conditional ones gated exactly as on Android: RLVa only
    /// when `rlvaEnabled`; Inspect 3D only when
    /// `developerMode && !diagnosticPickMode`.
    var visibleItems: [WorldToolsMenuItem] {
        var items: [WorldToolsMenuItem] = [.photo]
        if cockpit.visualLensAvailable { items.append(.visualLens) }
        if cockpit.canOpenEepEditor { items.append(.eepEditor) }
        items.append(contentsOf: [.gestures, .search, .camera, .quickTouch, .pictureInPicture, .highlightTransparent, .beacons])
        if cockpit.buildStudioAvailable { items.append(.buildStudio) }
        if cockpit.poserAvailable { items.append(.poser) }
        if cockpit.poseStandAvailable { items.append(.poseStand) }
        if cockpit.outfitsAvailable { items.append(.outfits) }
        if cockpit.avatarHealthAvailable { items.append(.avatarHealth) }
        if cockpit.animationExplorerAvailable { items.append(.animationExplorer) }
        if cockpit.scriptDebugAvailable { items.append(.scriptDebug) }
        if cockpit.soundExplorerAvailable { items.append(.soundExplorer) }
        if cockpit.pathfindingAvailable { items.append(.pathfinding) }
        if cockpit.rlvaEnabled { items.append(.rlva) }
        if cockpit.developerMode && !cockpit.diagnosticPickMode { items.append(.inspect3D) }
        let policyItems = WorldToolsSheetModel.visibleItems(cockpit.worldToolsVisibility)
        if policyItems.contains(where: { $0.identifier == WorldToolsMenuItem.mcpKillSwitch.testTag }) {
            items.append(.mcpKillSwitch)
        }
        if cockpit.mcpAgentAvailable { items.append(.mcpAgent) }
        return items.filter { supportedItems.contains($0) }
    }

    var body: some View {
        // The menu IS a ThemedToolPanel on Android ("World
        // Tools", subtitle verbatim, TopStart top 112 pt max
        // 380 pt per WorldDrawerMounts). The local header
        // (title + subtitle + "Done") is replaced by the
        // panel's own per-pack header; the close button keeps
        // the `tool_panel_close` identifier (the panel sets
        // it). The panel supplies the content padding
        // (14/14/10 per branch), so the old uniform
        // `.padding()` goes with the old header.
        ThemedToolPanel(
            title: "World Tools",
            subtitle: onToggleRenderStats != nil
                ? RenderStatsHudPolicy.worldToolsSubtitle
                : "Photo, Gestures, Search, Camera & Tap Mode",
            onClose: onClose
        ) {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 120), spacing: 8)],
                alignment: .leading,
                spacing: 8
            ) {
                ForEach(visibleItems, id: \.self) { item in
                    menuChip(for: item)
                    if item == .photo, let onToggleRenderStats {
                        ThemedHudChip(
                            label: RenderStatsHudPolicy.chipLabel(
                                statsVisible: renderStatsVisible
                            ),
                            systemImage: "gauge.with.dots.needle.33percent",
                            active: renderStatsVisible,
                            accessibilityId: RenderStatsHudPolicy.toggleChipIdentifier,
                            onTap: onToggleRenderStats
                        )
                        .frame(minHeight: max(48, RenderStatsHudPolicy.chipMinTouchHeightPt))
                        .accessibilityLabel(
                            RenderStatsHudPolicy.chipAccessibilityLabel(
                                statsVisible: renderStatsVisible
                            )
                        )
                    }
                }
            }
        }
        .linkpointFont(.body)
        .accessibilityIdentifier("world_tools_drawer")
    }

    @ViewBuilder
    private func menuChip(for item: WorldToolsMenuItem) -> some View {
        switch item {
        case .camera:
            ThemedHudChip(
                label: "Camera: \(cockpit.cameraModeLabel)",
                systemImage: item.systemImage,
                active: cockpit.cameraModeLabel != "Orbit",
                accessibilityId: item.testTag,
                onTap: { onSelectItem(.camera) }
            )
            .frame(minHeight: 48)
        case .quickTouch:
            ThemedHudChip(
                label: cockpit.quickTouchEnabled ? "Quick-Touch" : "Sheet Tap",
                systemImage: item.systemImage,
                active: cockpit.quickTouchEnabled,
                accessibilityId: item.testTag,
                onTap: onToggleQuickTouch
            )
            .frame(minHeight: 48)
        case .pictureInPicture:
            ThemedHudChip(
                label: AppLocalization.string(
                    PictureInPictureWorldToolsPolicy.labelKey(
                        enabled: pictureInPictureEnabled
                    ),
                    locale: locale
                ),
                systemImage: item.systemImage,
                active: pictureInPictureEnabled,
                accessibilityId: item.testTag,
                onTap: onTogglePictureInPicture
            )
            .frame(minHeight: max(48, PictureInPictureWorldToolsPolicy.minTouchTargetPt))
        case .highlightTransparent:
            ThemedHudChip(
                label: L10n.Shell.Beacons.highlightTransparent.localized(in: locale),
                systemImage: item.systemImage,
                active: cockpit.highlightTransparentEnabled,
                accessibilityId: item.testTag,
                onTap: { onSelectItem(.highlightTransparent) }
            )
            .frame(minHeight: 48)
        case .beacons:
            ThemedHudChip(
                label: L10n.Shell.Beacons.title.localized(in: locale),
                systemImage: item.systemImage,
                active: cockpit.hasActiveBeacon || cockpit.activeTool == .beacons,
                accessibilityId: item.testTag,
                onTap: { onSelectItem(.beacons) }
            )
            .frame(minHeight: 48)
        case .rlva:
            ThemedHudChip(
                label: cockpit.rlvaRestrictionCount > 0
                    ? "RLVa (\(cockpit.rlvaRestrictionCount))"
                    : "RLVa",
                systemImage: item.systemImage,
                active: cockpit.rlvaRestrictionCount > 0,
                accessibilityId: item.testTag,
                onTap: { onSelectItem(.rlva) }
            )
            .frame(minHeight: 48)
        case .poseStand:
            ThemedHudChip(
                label: item.label,
                subtitle: cockpit.poseStandActive ? "Active" : nil,
                systemImage: item.systemImage,
                active: cockpit.poseStandActive,
                accessibilityId: item.testTag,
                onTap: { onSelectItem(.poseStand) }
            )
            .frame(minHeight: 48)
        case .mcpKillSwitch:
            ThemedHudChip(
                label: cockpit.mcpKillSwitchEngaged ? "MCP Halted" : item.label,
                systemImage: cockpit.mcpKillSwitchEngaged ? "hand.raised.slash.fill" : item.systemImage,
                active: cockpit.mcpKillSwitchEngaged,
                accessibilityId: item.testTag,
                onTap: { onSelectItem(.mcpKillSwitch) }
            )
            .frame(minHeight: 48)
        default:
            ThemedHudChip(
                label: item.label,
                subtitle: item.subtitle,
                systemImage: item.systemImage,
                accessibilityId: item.testTag,
                onTap: { onSelectItem(item) }
            )
            .frame(minHeight: 48)
        }
    }
}

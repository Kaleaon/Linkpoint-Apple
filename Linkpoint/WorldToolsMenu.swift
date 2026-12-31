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

// MARK: - Workflow categories

/// Canonical 4 workflow categories mirroring `linkpoint-design/docs/react/src/components/WorldToolsMenu.jsx`
/// and `Linkpoint-Android`'s `WorldToolsMenuSheet.kt`.
enum WorldToolsCategory: String, CaseIterable, Hashable, Identifiable {
    case cameraPhoto = "camera_photo"
    case avatarAppearance = "avatar_appearance"
    case navigationWorld = "navigation_world"
    case diagnostics = "diagnostics"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cameraPhoto: return "Camera & Photo"
        case .avatarAppearance: return "Avatar & Appearance"
        case .navigationWorld: return "Navigation & World"
        case .diagnostics: return "Diagnostics"
        }
    }

    var icon: LinkpointIcon {
        switch self {
        case .cameraPhoto: return LinkpointIcons.Media.cameraSnapshot
        case .avatarAppearance: return LinkpointIcons.Avatar.profile
        case .navigationWorld: return LinkpointIcons.World.compass
        case .diagnostics: return LinkpointIcons.System.activity
        }
    }

    var accessibilityIdentifier: String {
        "world_tools_category_\(rawValue)"
    }
}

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
    case mcpAgent
    case mcpKillSwitch

    /// Canonical workflow category for progressive disclosure accordions.
    var category: WorldToolsCategory {
        switch self {
        case .photo, .camera, .visualLens, .eepEditor, .pictureInPicture:
            return .cameraPhoto
        case .gestures, .poser, .poseStand, .outfits, .avatarHealth, .animationExplorer:
            return .avatarAppearance
        case .search, .quickTouch, .buildStudio, .beacons, .soundExplorer:
            return .navigationWorld
        case .highlightTransparent, .inspect3D, .scriptDebug, .mcpAgent, .rlva, .mcpKillSwitch:
            return .diagnostics
        }
    }

    /// Active safety/integration controls surfaced in the compact top safety strip.
    var isSafetyControl: Bool {
        switch self {
        case .rlva, .mcpKillSwitch:
            return true
        default:
            return false
        }
    }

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

    /// Canonical icon from the unified `LinkpointIcons` registry.
    var icon: LinkpointIcon {
        switch self {
        case .photo: return LinkpointIcons.Media.cameraSnapshot
        case .visualLens: return LinkpointIcons.World.focusCamera
        case .eepEditor: return LinkpointIcons.World.environmentSun
        case .gestures: return LinkpointIcons.Avatar.gestureHand
        case .search: return LinkpointIcons.Action.search
        case .camera: return LinkpointIcons.Media.video
        case .quickTouch: return LinkpointIcons.World.teleportZap
        case .pictureInPicture: return LinkpointIcons.Layout.workspace
        case .highlightTransparent: return LinkpointIcons.World.focusCameraSoft
        case .beacons: return LinkpointIcons.Nav.radar
        case .rlva: return LinkpointIcons.System.permissionsShield
        case .inspect3D: return LinkpointIcons.System.bugReport
        case .buildStudio: return LinkpointIcons.World.buildTools
        case .poser: return LinkpointIcons.Avatar.stand
        case .poseStand: return LinkpointIcons.System.accessibility
        case .outfits: return LinkpointIcons.Avatar.outfit
        case .avatarHealth: return LinkpointIcons.Status.healthSafety
        case .animationExplorer: return LinkpointIcons.Avatar.animation
        case .scriptDebug: return LinkpointIcons.System.debugConsole
        case .soundExplorer: return LinkpointIcons.Media.volumeOn
        case .mcpAgent: return LinkpointIcons.System.automationBot
        case .mcpKillSwitch: return LinkpointIcons.Status.doNotDisturb
        }
    }

    var systemImage: String {
        icon.systemName
    }
}

// MARK: - The menu

/// The "World Tools" drawer (W5): progressive disclosure layout matching
/// Android `WorldToolsMenuSheet.kt` and Design `WorldToolsMenu.jsx`.
/// Renders a compact top safety strip (when `rlva` or `mcpKillSwitch` are active),
/// at most 6 pinned Quick Tools chips, and 4 collapsed-by-default workflow
/// `DisclosureGroup` accordions.
struct WorldToolsMenu: View {
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme

    /// Maximum number of primary Quick Tools rendered before expanding accordions
    /// (matches `MAX_PRIMARY_ACTIONS = 6` in Design and Android).
    static let maxQuickTools: Int = 6

    /// Minimum touch target height (48 pt) matching `defaults.minTouchTargetDp`.
    static let minTouchTargetPt: CGFloat = 48

    /// Default accordion expansion state: all 4 workflow accordions collapsed.
    static let defaultExpandedCategories: Set<WorldToolsCategory> = []

    /// Ordered primary Quick Tools candidates (capped at `maxQuickTools`).
    static let quickToolCandidates: [WorldToolsMenuItem] = [
        .photo,
        .camera,
        .search,
        .quickTouch,
        .gestures,
        .pictureInPicture,
    ]

    private static let safetyStripTitle = "Safety & Controls"
    private static let quickToolsTitle = "Quick Tools"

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

    @State private var expandedCategories: Set<WorldToolsCategory> = WorldToolsMenu.defaultExpandedCategories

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
        if cockpit.rlvaEnabled { items.append(.rlva) }
        if cockpit.developerMode && !cockpit.diagnosticPickMode { items.append(.inspect3D) }
        let policyItems = WorldToolsSheetModel.visibleItems(cockpit.worldToolsVisibility)
        if policyItems.contains(where: { $0.identifier == WorldToolsMenuItem.mcpKillSwitch.testTag }) {
            items.append(.mcpKillSwitch)
        }
        if cockpit.mcpAgentAvailable { items.append(.mcpAgent) }
        return items.filter { supportedItems.contains($0) }
    }

    /// Active safety controls (`rlva`, `mcpKillSwitch`) displayed in the top safety strip.
    var safetyItems: [WorldToolsMenuItem] {
        visibleItems.filter(\.isSafetyControl)
    }

    /// Pinned primary Quick Tools shown at the top before expanding accordions (capped at 6).
    var quickTools: [WorldToolsMenuItem] {
        let visibleSet = Set(visibleItems.filter { !$0.isSafetyControl })
        var primary = Self.quickToolCandidates.filter { visibleSet.contains($0) }
        if primary.count < Self.maxQuickTools {
            for item in visibleItems where !item.isSafetyControl && !primary.contains(item) {
                primary.append(item)
                if primary.count >= Self.maxQuickTools {
                    break
                }
            }
        }
        return Array(primary.prefix(Self.maxQuickTools))
    }

    /// Non-safety tools belonging to the given workflow accordion category.
    func categoryItems(for category: WorldToolsCategory) -> [WorldToolsMenuItem] {
        visibleItems.filter { !$0.isSafetyControl && $0.category == category }
    }

    /// Total tool count displayed in an accordion header badge (includes conditional Render Stats under Diagnostics).
    func categoryToolCount(for category: WorldToolsCategory) -> Int {
        let base = categoryItems(for: category).count
        if category == .diagnostics, onToggleRenderStats != nil {
            return base + 1
        }
        return base
    }

    private var gridColumns: [GridItem] {
        [GridItem(.adaptive(minimum: 120), spacing: 8)]
    }

    var body: some View {
        ThemedToolPanel(
            title: "World Tools",
            subtitle: onToggleRenderStats != nil
                ? RenderStatsHudPolicy.worldToolsSubtitle
                : "Photo, Gestures, Search, Camera & Tap Mode",
            onClose: onClose
        ) {
            VStack(alignment: .leading, spacing: 12) {
                if !safetyItems.isEmpty {
                    safetyStripSection
                }
                if !quickTools.isEmpty {
                    quickToolsSection
                }
                ForEach(WorldToolsCategory.allCases) { category in
                    if categoryToolCount(for: category) > 0 {
                        categoryAccordion(for: category)
                    }
                }
            }
        }
        .linkpointFont(.body)
        .accessibilityIdentifier("world_tools_drawer")
    }

    private var safetyStripSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                LinkpointIconImage(LinkpointIcons.System.permissionsShield)
                    .foregroundStyle(theme.scheme.error.color)
                Text(Self.safetyStripTitle)
                    .linkpointFont(.caption)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
            }
            LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 8) {
                ForEach(safetyItems, id: \.self) { item in
                    menuChip(for: item)
                }
            }
        }
        .accessibilityIdentifier("world_tools_safety_strip")
    }

    private var quickToolsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                LinkpointIconImage(LinkpointIcons.World.teleportZap)
                    .foregroundStyle(theme.scheme.primary.color)
                Text(Self.quickToolsTitle)
                    .linkpointFont(.caption)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
            }
            LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 8) {
                ForEach(quickTools, id: \.self) { item in
                    menuChip(for: item)
                }
            }
        }
        .accessibilityIdentifier("world_tools_quick_tools")
    }

    private func binding(for category: WorldToolsCategory) -> Binding<Bool> {
        Binding(
            get: { expandedCategories.contains(category) },
            set: { isExpanded in
                if isExpanded {
                    expandedCategories.insert(category)
                } else {
                    expandedCategories.remove(category)
                }
            }
        )
    }

    private func categoryAccordion(for category: WorldToolsCategory) -> some View {
        let items = categoryItems(for: category)
        let count = categoryToolCount(for: category)
        return DisclosureGroup(isExpanded: binding(for: category)) {
            LazyVGrid(columns: gridColumns, alignment: .leading, spacing: 8) {
                ForEach(items, id: \.self) { item in
                    menuChip(for: item)
                }
                if category == .diagnostics, let onToggleRenderStats {
                    renderStatsChip(onToggleRenderStats: onToggleRenderStats)
                }
            }
            .padding(.top, 6)
        } label: {
            HStack(spacing: 8) {
                LinkpointIconImage(category.icon)
                    .foregroundStyle(theme.scheme.primary.color)
                Text(category.title)
                    .linkpointFont(.subheadline)
                    .foregroundStyle(theme.scheme.onSurface.color)
                Spacer()
                Text("\(count)")
                    .linkpointFont(.caption)
                    .foregroundStyle(theme.scheme.onSurfaceVariant.color)
            }
            .frame(minHeight: Self.minTouchTargetPt)
            .contentShape(Rectangle())
        }
        .tint(theme.scheme.primary.color)
        .accessibilityIdentifier(category.accessibilityIdentifier)
    }

    private func renderStatsChip(onToggleRenderStats: @escaping () -> Void) -> some View {
        ThemedHudChip(
            label: RenderStatsHudPolicy.chipLabel(
                statsVisible: renderStatsVisible
            ),
            systemImage: LinkpointIcons.System.performanceFps.systemName,
            active: renderStatsVisible,
            accessibilityId: RenderStatsHudPolicy.toggleChipIdentifier,
            onTap: onToggleRenderStats
        )
        .frame(minHeight: max(Self.minTouchTargetPt, RenderStatsHudPolicy.chipMinTouchHeightPt))
        .accessibilityLabel(
            RenderStatsHudPolicy.chipAccessibilityLabel(
                statsVisible: renderStatsVisible
            )
        )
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
            .frame(minHeight: Self.minTouchTargetPt)
        case .quickTouch:
            ThemedHudChip(
                label: cockpit.quickTouchEnabled ? "Quick-Touch" : "Sheet Tap",
                systemImage: item.systemImage,
                active: cockpit.quickTouchEnabled,
                accessibilityId: item.testTag,
                onTap: onToggleQuickTouch
            )
            .frame(minHeight: Self.minTouchTargetPt)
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
            .frame(minHeight: max(Self.minTouchTargetPt, PictureInPictureWorldToolsPolicy.minTouchTargetPt))
        case .highlightTransparent:
            ThemedHudChip(
                label: L10n.Shell.Beacons.highlightTransparent.localized(in: locale),
                systemImage: item.systemImage,
                active: cockpit.highlightTransparentEnabled,
                accessibilityId: item.testTag,
                onTap: { onSelectItem(.highlightTransparent) }
            )
            .frame(minHeight: Self.minTouchTargetPt)
        case .beacons:
            ThemedHudChip(
                label: L10n.Shell.Beacons.title.localized(in: locale),
                systemImage: item.systemImage,
                active: cockpit.hasActiveBeacon || cockpit.activeTool == .beacons,
                accessibilityId: item.testTag,
                onTap: { onSelectItem(.beacons) }
            )
            .frame(minHeight: Self.minTouchTargetPt)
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
            .frame(minHeight: Self.minTouchTargetPt)
        case .poseStand:
            ThemedHudChip(
                label: item.label,
                subtitle: cockpit.poseStandActive ? "Active" : nil,
                systemImage: item.systemImage,
                active: cockpit.poseStandActive,
                accessibilityId: item.testTag,
                onTap: { onSelectItem(.poseStand) }
            )
            .frame(minHeight: Self.minTouchTargetPt)
        case .mcpKillSwitch:
            ThemedHudChip(
                label: cockpit.mcpKillSwitchEngaged ? "MCP Halted" : item.label,
                systemImage: cockpit.mcpKillSwitchEngaged
                    ? LinkpointIcons.Status.dangerous.systemName
                    : item.systemImage,
                active: cockpit.mcpKillSwitchEngaged,
                accessibilityId: item.testTag,
                onTap: { onSelectItem(.mcpKillSwitch) }
            )
            .frame(minHeight: Self.minTouchTargetPt)
        default:
            ThemedHudChip(
                label: item.label,
                subtitle: item.subtitle,
                systemImage: item.systemImage,
                accessibilityId: item.testTag,
                onTap: { onSelectItem(item) }
            )
            .frame(minHeight: Self.minTouchTargetPt)
        }
    }
}

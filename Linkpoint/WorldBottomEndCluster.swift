// WorldBottomEndCluster.swift — Mirror cycle 347 (STAGED, not landed)
//
// The W7 bottom-end cluster from Android `a60b1d1c`
// ("feat(viewer): add new UI layout packs and movement preferences",
// v2.0.0.106), remote Android head `d7557524`, `WorldScreen.kt`
// (blob `005e1121…`, re-pinned fresh this cycle, :1393–1705):
// BottomEnd column — HUD scale (only when a HUD is worn), the
// expandable Cam/Hover area (zoom ± / hover chip inside), Fly
// chip + Up/Down only while flying.
//
// Android pins (verified this cycle):
// - Bottom row (:1644–1705): "Cam" toggle
//   (`world_cam_controls_toggle`, selected while expanded OR
//   |hover| > 0.004), "Fly" chip (`world_fly_chip`, selected
//   while flying — turning fly off cancels the climb job),
//   "HUD" chip (`world_hud_button`, only when HUDs are worn;
//   one HUD toggles it, several open a menu with a "None" row).
// - Closing Cam hides the hover popover (`if (!next)
//   showHoverPopover = false`).
// - Expanded area (:1435–1595, `AnimatedVisibility` on
//   `camControlsExpanded`): hover chip (`world_hover_chip`,
//   label "Hover" or "Hover +0.20m" while |hover| > 0.004,
//   selected while the popover is open OR |hover| > 0.004),
//   zoom out (`world_zoom_out`, `cameraRig.zoom(+1.4)` —
//   positive metres = zoom OUT) and zoom in (`world_zoom_in`,
//   `cameraRig.zoom(−1.4)`), and the hover popover
//   (`world_hover_popover`, 240–300 dp wide) with a slider
//   (−0.5…+0.5 m, snap |v| < 0.015 to 0), ±0.01 steppers
//   (`world_hover_minus` / `world_hover_plus`), reset
//   (`world_hover_reset`), and close (`world_hover_close`).
// - Fly row (:1597–1625): Up (`world_fly_up`) / Down
//   (`world_fly_down`) only while flying — 350 ms vertical
//   step pulses (`pulseVerticalStep(±1)`), held buttons drive
//   the loop through `upPressed` / `downPressed`.
// - HUD scale row (:1400–1433): shown only while a HUD is
//   displayed (`displayedHud != null`): scale down
//   (`world_hud_scale_down`, −0.15), scale up
//   (`world_hud_scale_up`, +0.15), reset layout
//   (`world_hud_reset_layout`).
// - Constants: `CAMERA_ZOOM_STEP_METERS` 1.4,
//   `HUD_SCALE_STEP` 0.15.
//
// iOS parameters (D347-13…D347-16, see LANDING-NOTE.md §6):
// - No world viewport / renderer exists yet: zoom, HUD scale,
//   HUD select, and the camera rig have NO iOS verbs, so they
//   arrive as host callbacks (`WorldBottomEndActions`) —
//   recorded, never faked. Fly state comes from staged-344
//   `quickPrefsIsFlying` (the bridge owns it); hover height
//   from staged-344 `quickPrefsHoverHeight` +
//   `setQuickPrefsHoverHeight` (clamp ±0.50, snap 0.015,
//   dead-zone 0.004 — the 344 T6 rule, reused verbatim).
// - The hover slider follows the staged-344 draft pattern:
//   the slider binds to a draft and commits on edit end, so a
//   drag does not spam the (future) grid sync.
// - Up/Down reuse the cycle-346 dispatch loop's tap step
//   (`movementTapStep(.up, …)`, 350 ms) and the pressed state
//   feeds `MovementPressedButtons.up/down` — the same buttons
//   the DPad column reports, so held Up/Down fly through the
//   loop exactly as on Android.
// - iOS has no HUD surface at all yet: `wornHuds` defaults
//   empty and the HUD rows hide. The cluster is structurally
//   complete — when the HUD leg lands it feeds `wornHuds` /
//   `displayedHudId` and the rows appear with no code change.

import SwiftUI

// MARK: - HUD reference

/// One worn HUD (Android `wornHuds` entry): the local id the
/// renderer selects by, and the label the menu shows.
struct WorldHudRef: Equatable, Identifiable {
    var localId: Int64
    var label: String

    var id: Int64 { localId }
}

// MARK: - Constants (WorldScreen.kt file tail, verbatim)

enum WorldCameraConstants {
    /// Camera zoom step, metres (Android
    /// `CAMERA_ZOOM_STEP_METERS`). Positive = zoom OUT.
    static let zoomStepMeters: Float = 1.4
    /// HUD scale step (Android `HUD_SCALE_STEP`).
    static let hudScaleStep: Float = 0.15
    /// Hover-height slider range, metres (Android
    /// `valueRange = -0.5f..0.5f`).
    static let hoverMinMeters: Float = -0.5
    static let hoverMaxMeters: Float = 0.5
    /// Hover snap: |v| < 0.015 snaps to 0 (Android slider +
    /// staged-344 `QuickPrefsMath`, T6).
    static let hoverSnapMeters: Float = 0.015
    /// Hover dead-zone: |v| < 0.004 reads as 0 (Android chip
    /// selected rule + staged-344 `QuickPrefsMath`,
    /// `hoverResetEpsilon`).
    static let hoverDeadZoneMeters: Float = 0.004
    /// Hover stepper step, metres (Android ±0.01 buttons).
    static let hoverStepMeters: Float = 0.01
}

// MARK: - State (pure, testable)

/// The bottom-end cluster's whole input surface, as one struct.
/// The future world view feeds it from the bridge
/// (`quickPrefsIsFlying`, `quickPrefsHoverHeight`) and the
/// renderer (worn HUDs); until then every field has an honest
/// default and the cluster renders the at-rest bottom row
/// (Cam + Fly chips, no HUD, no Up/Down).
struct WorldBottomEndState: Equatable {
    /// Cam controls expanded (Android `camControlsExpanded`).
    var camExpanded: Bool = false
    /// Hover popover open (Android `showHoverPopover`).
    var hoverPopoverShown: Bool = false
    /// Local hover height, metres (Android `localHoverHeight`,
    /// staged-344 `quickPrefsHoverHeight`).
    var localHoverHeight: Float = 0
    /// Flying (Android `fly`, staged-344 `quickPrefsIsFlying`).
    var isFlying: Bool = false
    /// Worn HUDs (Android `wornHuds`). Empty until the HUD leg
    /// feeds it — the HUD chip and scale row hide.
    var wornHuds: [WorldHudRef] = []
    /// Displayed HUD local id, if one is shown (Android
    /// `displayedHud`). Nil until the HUD leg feeds it.
    var displayedHudId: Int64?

    /// The Cam chip selected rule, verbatim: expanded, OR a
    /// non-zero hover height (|hover| > 0.004).
    var camChipSelected: Bool {
        camExpanded || abs(localHoverHeight) > WorldCameraConstants.hoverDeadZoneMeters
    }

    /// The hover chip label, verbatim: "Hover" at rest, else
    /// "Hover +0.20m" (signed, two decimals) while
    /// |hover| > 0.004. (The "Hover" word itself is the
    /// `hover_height_chip` string — value unverified, see
    /// LANDING-NOTE.md §8 pin H1.)
    var hoverChipLabel: String {
        if abs(localHoverHeight) > WorldCameraConstants.hoverDeadZoneMeters {
            return String(format: "Hover %+.2fm", localHoverHeight)
        }
        return "Hover"
    }

    /// The hover chip selected rule, verbatim: popover open,
    /// OR a non-zero hover height.
    var hoverChipSelected: Bool {
        hoverPopoverShown || abs(localHoverHeight) > WorldCameraConstants.hoverDeadZoneMeters
    }

    var hudScaleRowVisible: Bool { displayedHudId != nil }
    var hudChipVisible: Bool { !wornHuds.isEmpty }
    var flyUpDownVisible: Bool { isFlying }

    /// Toggle Cam: closing it hides the hover popover
    /// (Android: `if (!next) showHoverPopover = false`).
    mutating func toggleCam() {
        camExpanded.toggle()
        if !camExpanded { hoverPopoverShown = false }
    }

    mutating func toggleHoverPopover() {
        hoverPopoverShown.toggle()
    }

    mutating func closeHoverPopover() {
        hoverPopoverShown = false
    }
}

// MARK: - Actions (host callbacks — the renderer verbs live here)

/// Everything the cluster asks the world view / renderer to do.
/// All default to no-op: the cluster never calls a verb that
/// does not exist. The world view wires each one when its leg
/// lands (zoom / HUD scale / HUD select are renderer verbs;
/// hover + fly go through staged-344 bridge state).
struct WorldBottomEndActions {
    /// Zoom the camera rig by metres (Android
    /// `cameraRig.zoom(±1.4)` — positive = OUT).
    var onZoomBy: (Float) -> Void = { _ in }
    /// Set the hover height (Android
    /// `host.setLocalHoverHeight`, staged-344
    /// `setQuickPrefsHoverHeight`). `syncImmediately` mirrors
    /// the Android signature (reset / steppers pass true,
    /// slider drags pass false).
    var onSetHoverHeight: (Float, Bool) -> Void = { _, _ in }
    /// Toggle fly (Android `fly = nextFly`; off cancels the
    /// climb job — the world view owns that half).
    var onToggleFly: (Bool) -> Void = { _ in }
    /// Fly step pulse (Android `pulseVerticalStep(±1)`,
    /// 350 ms). The world view wires this to
    /// `bridge.movementTapStep(.up, …)`.
    var onFlyStep: (Int) -> Void = { _ in }
    /// Fly Up/Down held state (Android `upPressed` /
    /// `downPressed` — the dispatch loop's `MovementPressedButtons`).
    var onFlyPressedChanged: (_ up: Bool?, _ down: Bool?) -> Void = { _, _ in }
    /// HUD scale by step (Android
    /// `renderer.adjustHudScale(±0.15)`).
    var onHudScaleBy: (Float) -> Void = { _ in }
    /// Reset HUD scale + position (Android
    /// `renderer.resetHudLayout()`).
    var onResetHudLayout: () -> Void = {}
    /// Select a HUD by local id, or nil for none (Android
    /// `renderer.selectHud(…)`).
    var onSelectHud: (Int64?) -> Void = { _ in }
}

// MARK: - The cluster (W7)

/// The W7 bottom-end cluster: HUD scale row (only while a HUD
/// is displayed), the expandable Cam/Hover area, Fly Up/Down
/// (only while flying), and the bottom row (Cam toggle, Fly
/// chip, HUD chip). BottomEnd, 6 pt spacing, 12 pt padding —
/// the host places it BottomEnd with the chat-bar clearance.
struct WorldBottomEndCluster: View {
    @Environment(\.linkpointTheme) private var theme
    @Binding var state: WorldBottomEndState
    var actions: WorldBottomEndActions = WorldBottomEndActions()

    /// Hover slider draft (the staged-344 pattern): the slider
    /// binds to the draft and commits on edit end.
    @State private var hoverDraft: Double = 0

    var body: some View {
        VStack(alignment: .trailing, spacing: 6) {
            if state.hudScaleRowVisible {
                hudScaleRow
            }
            if state.camExpanded {
                camExpandedArea
            }
            if state.flyUpDownVisible {
                flyUpDownRow
            }
            bottomRow
        }
        .padding(12)
        .tint(theme.scheme.primary.color)
        .linkpointFont(.body)
    }

    // MARK: HUD scale (only while a HUD is displayed)

    private var hudScaleRow: some View {
        HStack(spacing: 6) {
            Button(action: { actions.onHudScaleBy(-WorldCameraConstants.hudScaleStep) }, label: {
                Image(systemName: "minus")
            })
            .buttonStyle(.bordered)
            .frame(minWidth: 48, minHeight: 48)
            .accessibilityLabel("Decrease HUD scale")
            .accessibilityIdentifier("world_hud_scale_down")
            Button(action: { actions.onHudScaleBy(WorldCameraConstants.hudScaleStep) }, label: {
                Image(systemName: "plus")
            })
            .buttonStyle(.bordered)
            .frame(minWidth: 48, minHeight: 48)
            .accessibilityLabel("Increase HUD scale")
            .accessibilityIdentifier("world_hud_scale_up")
            Button(action: actions.onResetHudLayout) {
                Image(systemName: "crop")
            }
            .buttonStyle(.bordered)
            .frame(minWidth: 48, minHeight: 48)
            .accessibilityLabel("Reset HUD scale and position")
            .accessibilityIdentifier("world_hud_reset_layout")
        }
    }

    // MARK: Cam expanded area (zoom ± / hover chip + popover)

    private var camExpandedArea: some View {
        VStack(alignment: .trailing, spacing: 6) {
            HStack(spacing: 6) {
                Button(action: { state.toggleHoverPopover() }, label: {
                    Text(state.hoverChipLabel)
                })
                .buttonStyle(.bordered)
                .controlSize(.small)
                .tint(state.hoverChipSelected ? .accentColor : nil)
                .frame(minHeight: 48)
                .accessibilityIdentifier("world_hover_chip")
                Button(action: { actions.onZoomBy(WorldCameraConstants.zoomStepMeters) }, label: {
                    Image(systemName: "magnifyingglass")
                })
                .buttonStyle(.bordered)
                .frame(minWidth: 48, minHeight: 48)
                .accessibilityLabel("Zoom out")
                .accessibilityIdentifier("world_zoom_out")
                Button(action: { actions.onZoomBy(-WorldCameraConstants.zoomStepMeters) }, label: {
                    Image(systemName: "magnifyingglass.circle")
                })
                .buttonStyle(.bordered)
                .frame(minWidth: 48, minHeight: 48)
                .accessibilityLabel("Zoom in")
                .accessibilityIdentifier("world_zoom_in")
            }
            if state.hoverPopoverShown {
                hoverPopover
            }
        }
    }

    private var hoverPopover: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                #if canImport(UIKit)
                    Text(String(format: "Hover Height · %+.2f m", state.localHoverHeight))
                        .linkpointFont(.headline)
                        .linkpointHeading(.h2)
                #else
                    Text(String(format: "Hover Height · %+.2f m", state.localHoverHeight))
                        .linkpointFont(.headline)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityHeading(.h2)
                #endif
                Spacer()
                Button(action: { state.closeHoverPopover() }, label: {
                    Image(systemName: "xmark")
                })
                .buttonStyle(.bordered)
                .frame(minWidth: 48, minHeight: 48)
                .accessibilityLabel("Close hover height")
                .accessibilityIdentifier("world_hover_close")
            }
            AccessibleLabeledSlider(
                label: "Hover Height",
                value: Binding(
                    get: { hoverDraft },
                    set: { hoverDraft = $0 }
                ),
                range: Double(WorldCameraConstants.hoverMinMeters) ... Double(WorldCameraConstants.hoverMaxMeters),
                accessibilityIdentifier: "world_hover_slider",
                onEditingChanged: { editing in
                    if !editing {
                        commitHoverDraft()
                    }
                },
                formatValue: { AccessibleControlsDefaults.formatSignedMeters($0) }
            )
            .onAppear { hoverDraft = Double(state.localHoverHeight) }
            HStack {
                Button(action: {
                    actions.onSetHoverHeight(state.localHoverHeight - WorldCameraConstants.hoverStepMeters, true)
                }, label: {
                    Image(systemName: "minus")
                })
                .buttonStyle(.bordered)
                .frame(minWidth: 48, minHeight: 48)
                .accessibilityLabel("Decrease hover height")
                .accessibilityIdentifier("world_hover_minus")
                Spacer()
                Button(action: {
                    actions.onSetHoverHeight(0, true)
                }, label: {
                    Text(L10n.Shell.Common.reset.key)
                })
                .buttonStyle(.bordered)
                .frame(minHeight: 48)
                .accessibilityIdentifier("world_hover_reset")
                Spacer()
                Button(action: {
                    actions.onSetHoverHeight(state.localHoverHeight + WorldCameraConstants.hoverStepMeters, true)
                }, label: {
                    Image(systemName: "plus")
                })
                .buttonStyle(.bordered)
                .frame(minWidth: 48, minHeight: 48)
                .accessibilityLabel("Increase hover height")
                .accessibilityIdentifier("world_hover_plus")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(minWidth: 240, maxWidth: 300)
        .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 12))
        .accessibilityIdentifier("world_hover_popover")
    }

    /// Commit the slider draft: snap |v| < 0.015 to 0
    /// (Android slider + staged-344 T6), then set.
    private func commitHoverDraft() {
        var snapped = Float(hoverDraft)
        if abs(snapped) < WorldCameraConstants.hoverSnapMeters { snapped = 0 }
        actions.onSetHoverHeight(snapped, false)
    }

    // MARK: Fly Up/Down (only while flying)

    private var flyUpDownRow: some View {
        HStack(spacing: 6) {
            WorldPadButton(
                label: "Up",
                systemImage: "chevron.up",
                accessibilityId: "world_fly_up",
                onPressedChanged: { actions.onFlyPressedChanged($0, nil) },
                onTapStep: { actions.onFlyStep(1) }
            )
            WorldPadButton(
                label: "Down",
                systemImage: "chevron.down",
                accessibilityId: "world_fly_down",
                onPressedChanged: { actions.onFlyPressedChanged(nil, $0) },
                onTapStep: { actions.onFlyStep(-1) }
            )
        }
    }

    // MARK: Bottom row (Cam toggle, Fly chip, HUD chip)

    private var bottomRow: some View {
        HStack(spacing: 6) {
            Button(action: { state.toggleCam() }, label: {
                Label(L10n.Shell.World.cam.key, systemImage: "video.fill")
            })
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(state.camChipSelected ? .accentColor : nil)
            .frame(minHeight: 48)
            .accessibilityIdentifier("world_cam_controls_toggle")
            Button(action: { actions.onToggleFly(!state.isFlying) }, label: {
                Text(L10n.Shell.World.fly.key)
            })
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(state.isFlying ? .accentColor : nil)
            .frame(minHeight: 48)
            .accessibilityIdentifier("world_fly_chip")
            if state.hudChipVisible {
                hudChip
            }
        }
    }

    private var hudChip: some View {
        Menu {
            ForEach(state.wornHuds) { hud in
                Button(action: { actions.onSelectHud(hud.localId) }, label: {
                    Text(state.displayedHudId == hud.localId ? "\(hud.label) · shown" : hud.label)
                })
            }
            Button(action: { actions.onSelectHud(nil) }, label: {
                Text(L10n.Shell.Common.none.key)
            })
        } label: {
            Text("HUD")
                .frame(minHeight: 48)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
        .tint(state.displayedHudId != nil ? .accentColor : nil)
        .accessibilityIdentifier("world_hud_button")
    }
}

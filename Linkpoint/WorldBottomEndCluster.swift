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
    var attachmentPoint: Int = 35

    var id: Int64 { localId }
}

// MARK: - Constants (WorldScreen.kt file tail, verbatim)

enum WorldCameraConstants {
    /// Camera zoom step, metres (Android
    /// `CAMERA_ZOOM_STEP_METERS`). Positive = zoom OUT.
    static let zoomStepMeters: Float = 1.4
    /// HUD scale step (Android `HUD_SCALE_STEP`).
    static let hudScaleStep: Float = 0.15
    /// Hover-height slider range, metres (single source of truth in `HoverHeightSyncPolicy`).
    static let hoverMinMeters: Float = HoverHeightSyncPolicy.hoverMin
    static let hoverMaxMeters: Float = HoverHeightSyncPolicy.hoverMax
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
    /// Seated on an object (host movementLocomotion).
    var isSeated: Bool = false
    /// Ground-sitting (host movementLocomotion).
    var isGroundSitting: Bool = false
    /// Posture cluster expanded by the expander chip
    /// (Android 624b7af2 postureExpanded, c861).
    var postureExpanded: Bool = false
    /// Live session (Android driveState.isConnected);
    /// host-fed, defaults false so an unfed cluster
    /// never offers a sit it cannot send (s1794).
    var isConnected: Bool = false
    /// RLVa run/sit restrictions for the posture chip
    /// (host-fed from rlvaRunSitRestrictions, s1794).
    var rlvaRunSitRestrictions =
        RlvaRunSitLockPolicy.Restrictions()
    /// Falling/jumping locomotion (Android
    /// locomotion.isFalling/isJumping, 1b736aa3);
    /// host-fed from movementLocomotion (s1795),
    /// whose AvatarAnimation bridge source is
    /// still owed, so both stay false until then.
    var isFalling: Bool = false
    var isJumping: Bool = false
    /// Worn HUDs (Android `wornHuds`). Empty until the HUD leg
    /// feeds it — the HUD chip and scale row hide.
    var wornHuds: [WorldHudRef] = []
    /// Displayed HUD local id, if one is shown (Android
    /// `displayedHud`). Nil until the HUD leg feeds it.
    var displayedHudId: Int64?
    /// Firestorm-style Show HUD Attachments toggle displaying all worn HUDs at their slot anchors.
    var showAllHuds: Bool = false
    /// Currently visible HUD root local ids in back-to-front z-order.
    var visibleHudIds: [Int64] = []
    /// Front-most visible HUD root local id (end of `visibleHudIds`), if any.
    var frontHudId: Int64?
    /// RLVa `@showhud=n` held (session 1473): the HUD chip menu
    /// (selector) and scale row hide with the HUDs themselves, so
    /// worn-HUD names do not leak and the durable displayed/showAll
    /// selection cannot be mutated while hidden. A touch lock
    /// alone does not hide the selector.
    var rlvaHudHidden: Bool = false
    /// Resident-driven live HUD hide toggle (`Hide HUDs` / `Option+Shift+H`):
    /// hides the scale row and dims the HUD chip without hiding the chip itself
    /// so the resident can restore HUDs in one tap.
    var userHudHidden: Bool = false
    /// Mouselook suppression held (session 1749,
    /// Android PR #3003 hiddenByMouselook): worn
    /// HUDs are hidden by first-person mouselook
    /// because show_huds_in_mouselook is off. Fed
    /// by the host alongside the c905 render gate;
    /// durable displayed/showAll state is untouched.
    var mouselookHudHidden: Bool = false
    /// Precision 4x HUD loupe mode enabled from the HUD menu.
    var hudLoupeModeEnabled: Bool = false
    /// Record-macro mode armed so the next HUD loupe tap pins a durable macro.
    var hudRecordMacroModeEnabled: Bool = false
    /// Collapsible bottom HUD macro strip visibility toggle.
    var hudMacroStripVisible: Bool = false
    /// Count of saved pinned HUD tap macros.
    var hudMacroCount: Int = 0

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
    func hoverChipLabel(locale: Locale = .current) -> String {
        if abs(localHoverHeight) > WorldCameraConstants.hoverDeadZoneMeters {
            return String(
                format: "Hover %+.2fm", locale: locale, localHoverHeight
            )
        }
        return "Hover"
    }

    /// The hover chip selected rule, verbatim: popover open,
    /// OR a non-zero hover height.
    var hoverChipSelected: Bool {
        hoverPopoverShown || abs(localHoverHeight) > WorldCameraConstants.hoverDeadZoneMeters
    }

    var hudScaleRowVisible: Bool {
        !rlvaHudHidden
            && !userHudHidden
            && !mouselookHudHidden
            && (displayedHudId != nil || (showAllHuds && !wornHuds.isEmpty))
    }

    var hudChipVisible: Bool { !rlvaHudHidden && !wornHuds.isEmpty }

    /// Android world_hud_mouselook_hidden_notice
    /// surface condition: mouselook is the reason
    /// worn HUDs are hidden. RLVa hiding wins its
    /// own notice (and hides the chip), so the two
    /// explanations never stack.
    var mouselookHiddenNoticeVisible: Bool {
        mouselookHudHidden && !rlvaHudHidden
            && !wornHuds.isEmpty
    }

    /// Android canShowHuds selection gating: while
    /// mouselook hides the HUDs, Show All / per-HUD /
    /// bring-to-front / None cannot mutate the
    /// durable selection sight-unseen.
    var hudSelectionEnabled: Bool {
        !mouselookHiddenNoticeVisible
    }

    /// s1695 policy driving the live cluster (c861).
    var posturePlan: HudPostureDisclosurePlan {
        HudPostureDisclosurePolicy.plan(
            isSeated: isSeated, isFlying: isFlying,
            isGroundSitting: isGroundSitting,
            postureExpanded: postureExpanded
        )
    }

    var flyUpDownVisible: Bool {
        posturePlan.showVerticalRow
    }

    /// Posture Sit/Stand chip enable (s1794, Android
    /// isSitChipEnabled via the toggle translation in
    /// RlvaRunSitLockPolicy.postureChipEnabled).
    var postureChipEnabled: Bool {
        RlvaRunSitLockPolicy.postureChipEnabled(
            isConnected: isConnected,
            isSeated: isSeated,
            restrictions: rlvaRunSitRestrictions,
            isFlying: isFlying,
            isFalling: isFalling,
            isJumping: isJumping
        )
    }

    /// VoiceOver locked state for the posture chip
    /// (Android rlvaLockedState semantics, s1794).
    var postureChipRlvaLocked: Bool {
        RlvaRunSitLockPolicy.postureChipRlvaLocked(
            isSeated: isSeated,
            restrictions: rlvaRunSitRestrictions
        )
    }

    var hasMultipleVisibleHuds: Bool { !rlvaHudHidden && visibleHudIds.count > 1 }

    func isHudFront(_ localId: Int64) -> Bool {
        hasMultipleVisibleHuds && visibleHudIds.contains(localId) && frontHudId == localId
    }

    func canBringHudToFront(_ localId: Int64) -> Bool {
        hasMultipleVisibleHuds && visibleHudIds.contains(localId) && frontHudId != localId
    }

    /// Toggle Cam: closing it hides the hover popover
    /// (Android: `if (!next) showHoverPopover = false`).
    mutating func togglePostureExpanded() {
        postureExpanded.toggle()
    }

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

// MARK: - Hover slider draft sync (pure, testable)

/// Synchronizes the hover-height slider draft with `state.localHoverHeight`
/// so minus/plus/reset taps and external state updates move the slider thumb
/// immediately without interrupting an active drag.
struct WorldHoverDraftSync: Equatable {
    var draft: Double = 0
    var isEditing: Bool = false

    static func clamped(_ meters: Float) -> Float {
        HoverHeightSyncPolicy.resolvedHover(hoverZ: meters)
    }

    static func snapped(_ draft: Double) -> Float {
        guard draft.isFinite else { return 0 }
        var value = clamped(Float(draft))
        if abs(value) < WorldCameraConstants.hoverSnapMeters {
            value = 0
        }
        return value
    }

    static func formattedInput(_ meters: Float) -> String {
        String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), clamped(meters))
    }

    mutating func applyNumericInput(_ text: String) -> Float? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let parsed = Float(trimmed),
              let clampedValue = HoverHeightSyncPolicy.clampedHover(parsed) else {
            return nil
        }
        isEditing = false
        draft = Double(clampedValue)
        return clampedValue
    }

    mutating func syncFromState(_ localHoverHeight: Float) {
        guard !isEditing else { return }
        draft = Double(Self.clamped(localHoverHeight))
    }

    mutating func applyStep(delta: Float, from localHoverHeight: Float) -> Float {
        let next = Self.clamped(localHoverHeight + delta)
        isEditing = false
        draft = Double(next)
        return next
    }

    mutating func applyReset() -> Float {
        isEditing = false
        draft = 0
        return 0
    }

    mutating func commitDrag() -> Float {
        isEditing = false
        let snappedValue = Self.snapped(draft)
        draft = Double(snappedValue)
        return snappedValue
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
    /// Promote an already-visible background HUD to the front layer.
    var onBringHudToFront: (Int64) -> Void = { _ in }
    /// Toggle Firestorm-style Show All HUD Attachments mode.
    var onSetShowAllHuds: (Bool) -> Void = { _ in }
    /// Toggle resident-driven live HUD visibility without clearing selection or layout.
    var onSetUserHudHidden: (Bool) -> Void = { _ in }
    /// Toggle 4x precision HUD loupe mode.
    var onToggleHudLoupeMode: () -> Void = {}
    /// Toggle record-macro mode (arms pin-on-release for the next HUD tap).
    var onToggleHudRecordMacroMode: () -> Void = {}
    /// Toggle visibility of the collapsible bottom HUD macro strip.
    var onToggleHudMacroStrip: () -> Void = {}
    /// Sit on the ground (posture Sit chip, c861).
    var onSitOnGround: () -> Void = {}
    /// Stand up (posture Stand chip while seated).
    var onStandUp: () -> Void = {}
}

// MARK: - The cluster (W7)

/// The W7 bottom-end cluster: HUD scale row (only while a HUD
/// is displayed), the expandable Cam/Hover area, Fly Up/Down
/// (only while flying), and the bottom row (Cam toggle, Fly
/// chip, HUD chip). BottomEnd, 6 pt spacing, 12 pt padding —
/// the host places it BottomEnd with the chat-bar clearance.
struct WorldBottomEndCluster: View {
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointReduceTransparency) private var reduceTransparency
    @Environment(\.locale) private var locale
    @Binding var state: WorldBottomEndState
    var actions: WorldBottomEndActions = WorldBottomEndActions()

    /// Hover slider draft + active drag state (the staged-344 pattern):
    /// the slider binds to the draft, commits on edit end, and stays in sync
    /// with stepper/reset taps and external `state.localHoverHeight` changes.
    @State private var hoverDraftSync = WorldHoverDraftSync()
    @State private var hoverNumericText: String = "0.000"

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
            if state.posturePlan.showSitChip {
                postureSitRow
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
            ThemedHudIconButton(
                systemImage: "minus",
                accessibilityLabel: "Decrease HUD scale",
                accessibilityId: "world_hud_scale_down",
                onTap: { actions.onHudScaleBy(-WorldCameraConstants.hudScaleStep) }
            )
            ThemedHudIconButton(
                systemImage: "plus",
                accessibilityLabel: "Increase HUD scale",
                accessibilityId: "world_hud_scale_up",
                onTap: { actions.onHudScaleBy(WorldCameraConstants.hudScaleStep) }
            )
            ThemedHudIconButton(
                systemImage: "crop",
                accessibilityLabel: "Reset HUD scale and position",
                accessibilityId: "world_hud_reset_layout",
                onTap: actions.onResetHudLayout
            )
        }
    }

    // MARK: Cam expanded area (zoom ± / hover chip + popover)

    private var camExpandedArea: some View {
        VStack(alignment: .trailing, spacing: 6) {
            HStack(spacing: 6) {
                ThemedHudChip(
                    label: state.hoverChipLabel(locale: locale),
                    active: state.hoverChipSelected,
                    selected: state.hoverChipSelected,
                    accessibilityId: "world_hover_chip",
                    onTap: { state.toggleHoverPopover() }
                )
                .frame(minHeight: 48)
                ThemedHudIconButton(
                    systemImage: WorldHudSymbols.zoomOut,
                    accessibilityLabel: "Zoom out",
                    accessibilityId: "world_zoom_out",
                    onTap: { actions.onZoomBy(WorldCameraConstants.zoomStepMeters) }
                )
                ThemedHudIconButton(
                    systemImage: WorldHudSymbols.zoomIn,
                    accessibilityLabel: "Zoom in",
                    accessibilityId: "world_zoom_in",
                    onTap: { actions.onZoomBy(-WorldCameraConstants.zoomStepMeters) }
                )
            }
            if state.hoverPopoverShown {
                hoverPopover
            }
        }
    }

    private var hoverPopover: some View {
        let pack = theme.layout
        let scheme = theme.scheme
        let radii = ThemedToolChromeGeometry.panelCornerRadii(navChrome: pack.navChrome, pack: pack)
        let shape = radii.shape()
        let fill = ThemedToolChromeGeometry.panelContainerFill(
            navChrome: pack.navChrome,
            scheme: scheme,
            reduceTransparency: reduceTransparency || !theme.glassEffectsEnabled
        )
        let border = ThemedToolChromeGeometry.panelBorder(
            navChrome: pack.navChrome,
            accent: scheme.primary,
            scheme: scheme
        ) ?? ChromeBorder(width: max(pack.borderWidth, 1), rgb: scheme.outlineVariant, alpha: 0.75)
        let foreground = ColorContrast.ensureMinContrast(fg: scheme.onSurface, bg: fill.rgb).color
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                #if canImport(UIKit)
                    Text(QuickPrefsMath.hoverLabel(state.localHoverHeight, locale: locale))
                        .linkpointFont(.headline)
                        .foregroundStyle(foreground)
                        .linkpointHeading(.h2)
                #else
                    Text(QuickPrefsMath.hoverLabel(state.localHoverHeight, locale: locale))
                        .linkpointFont(.headline)
                        .foregroundStyle(foreground)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityHeading(.h2)
                #endif
                Spacer()
                ThemedHudIconButton(
                    systemImage: "xmark",
                    accessibilityLabel: "Close hover height",
                    accessibilityId: "world_hover_close",
                    onTap: { state.closeHoverPopover() }
                )
            }
            AccessibleLabeledSlider(
                label: L10n.Shell.Ui.hoverHeight.localized(in: locale),
                value: Binding(
                    get: { hoverDraftSync.draft },
                    set: { hoverDraftSync.draft = $0 }
                ),
                range: Double(WorldCameraConstants.hoverMinMeters) ... Double(WorldCameraConstants.hoverMaxMeters),
                accessibilityIdentifier: "world_hover_slider",
                onEditingChanged: { editing in
                    hoverDraftSync.isEditing = editing
                    if !editing {
                        commitHoverDraft()
                    }
                },
                formatValue: { AccessibleControlsDefaults.formatSignedMeters($0, locale: locale) }
            )
            .onAppear {
                hoverDraftSync.syncFromState(state.localHoverHeight)
                hoverNumericText = WorldHoverDraftSync.formattedInput(state.localHoverHeight)
            }
            .onChange(of: state.localHoverHeight) { _, newValue in
                hoverDraftSync.syncFromState(newValue)
                if !hoverDraftSync.isEditing {
                    hoverNumericText = WorldHoverDraftSync.formattedInput(newValue)
                }
            }
            // Bevel per-field
            // adoption (s2240): the
            // hover height well
            // takes the s2157
            // AccessibleLabeledTextField
            // opt-in (sunken,
            // rimless), host on the
            // field control, caption
            // label outside the
            // overlay, per field not
            // to the popover body.
            // bevelEnabled is true:
            // the hover height
            // field has no disabled
            // gate. The s2063 gate
            // keeps non-skeuomorph
            // packs unchanged (host
            // nil on shipped packs,
            // G-544-1); the overlay
            // is decorative and
            // hit-test-transparent,
            // label, binding,
            // identifier, rounded
            // border style and
            // submit commit
            // untouched.
            AccessibleLabeledTextField(
                L10n.Shell.Ui.hoverHeight.localized(in: locale),
                text: $hoverNumericText,
                prompt: "0.000",
                accessibilityIdentifier: "world_hover_input",
                bevelEnabled: true,
                bevelIsRectangular: theme.layout.cornerSmall == 0,
                bevelCornerSmallPt: theme.layout.cornerSmall
            )
            .textFieldStyle(.roundedBorder)
            .onSubmit {
                commitHoverNumericInput()
            }
            HStack {
                ThemedHudIconButton(
                    systemImage: "minus",
                    accessibilityLabel: "Decrease hover height",
                    accessibilityId: "world_hover_minus",
                    onTap: {
                        let next = hoverDraftSync.applyStep(
                            delta: -WorldCameraConstants.hoverStepMeters,
                            from: state.localHoverHeight
                        )
                        state.localHoverHeight = next
                        hoverNumericText = WorldHoverDraftSync.formattedInput(next)
                        actions.onSetHoverHeight(next, true)
                    }
                )
                Spacer()
                ThemedHudChip(
                    label: L10n.Shell.Common.reset.localized(in: locale),
                    accessibilityId: "world_hover_reset",
                    onTap: {
                        let next = hoverDraftSync.applyReset()
                        state.localHoverHeight = next
                        hoverNumericText = WorldHoverDraftSync.formattedInput(next)
                        actions.onSetHoverHeight(next, true)
                    }
                )
                .frame(minHeight: 48)
                Spacer()
                ThemedHudIconButton(
                    systemImage: "plus",
                    accessibilityLabel: "Increase hover height",
                    accessibilityId: "world_hover_plus",
                    onTap: {
                        let next = hoverDraftSync.applyStep(
                            delta: WorldCameraConstants.hoverStepMeters,
                            from: state.localHoverHeight
                        )
                        state.localHoverHeight = next
                        hoverNumericText = WorldHoverDraftSync.formattedInput(next)
                        actions.onSetHoverHeight(next, true)
                    }
                )
            }
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(minWidth: 240, maxWidth: 300)
        .background(shape.fill(fill.color))
        .overlay(shape.stroke(border.color, lineWidth: border.width))
        .clipShape(shape)
        .accessibilityIdentifier("world_hover_popover")
    }

    /// Commit the slider draft: snap |v| < 0.015 to 0
    /// (Android slider + staged-344 T6), then set.
    private func commitHoverDraft() {
        let snapped = hoverDraftSync.commitDrag()
        state.localHoverHeight = snapped
        hoverNumericText = WorldHoverDraftSync.formattedInput(snapped)
        actions.onSetHoverHeight(snapped, false)
    }

    private func commitHoverNumericInput() {
        guard let next = hoverDraftSync.applyNumericInput(hoverNumericText) else {
            hoverNumericText = WorldHoverDraftSync.formattedInput(state.localHoverHeight)
            return
        }
        state.localHoverHeight = next
        hoverNumericText = WorldHoverDraftSync.formattedInput(next)
        actions.onSetHoverHeight(next, true)
    }

    // MARK: Fly Up/Down (only while flying)

    private var flyUpDownRow: some View {
        HStack(spacing: 6) {
            WorldPadButton(
                label: state.isFlying ? "Up" : "Jump",
                systemImage: "chevron.up",
                accessibilityId: "world_fly_up",
                onPressedChanged: { actions.onFlyPressedChanged($0, nil) },
                onTapStep: { actions.onFlyStep(1) }
            )
            WorldPadButton(
                label: state.isFlying ? "Down" : "Crouch",
                systemImage: "chevron.down",
                accessibilityId: "world_fly_down",
                onPressedChanged: { actions.onFlyPressedChanged(nil, $0) },
                onTapStep: { actions.onFlyStep(-1) }
            )
        }
    }

    // MARK: Posture Sit/Stand chip (c861)

    private var postureSitRow: some View {
        ThemedHudChip(
            label: (state.isSeated
                ? L10n.Shell.Ui.stand
                : L10n.Shell.Ui.sit).localized(in: locale),
            systemImage: "figure.seated.side",
            active: state.isSeated,
            selected: state.isSeated,
            accessibilityId: "world_posture_sit_chip",
            accessibilityValue: state.postureChipRlvaLocked
                ? RlvaRunSitLockPolicy.lockedStateLabel
                : nil,
            onTap: {
                if state.isSeated {
                    actions.onStandUp()
                } else {
                    actions.onSitOnGround()
                }
            }
        )
        .disabled(!state.postureChipEnabled)
        .opacity(state.postureChipEnabled ? 1 : 0.45)
        .frame(minHeight: 48)
    }

    // MARK: Bottom row (Cam toggle, Fly chip, HUD chip)

    private var bottomRow: some View {
        HStack(spacing: 6) {
            ThemedHudChip(
                label: L10n.Shell.World.cam.localized(in: locale),
                systemImage: WorldHudSymbols.camera,
                active: state.camChipSelected,
                selected: state.camChipSelected,
                accessibilityId: "world_cam_controls_toggle",
                onTap: { state.toggleCam() }
            )
            .frame(minHeight: 48)
            ThemedHudChip(
                label: L10n.Shell.World.fly.localized(in: locale),
                active: state.isFlying,
                selected: state.isFlying,
                accessibilityId: "world_fly_chip",
                onTap: { actions.onToggleFly(!state.isFlying) }
            )
            .frame(minHeight: 48)
            if state.posturePlan.showExpander {
                ThemedHudChip(
                    label: L10n.Shell.QuickPrefs.postureControlsCd
                        .localized(in: locale),
                    systemImage: "figure.stand",
                    active: state.postureExpanded,
                    selected: state.postureExpanded,
                    accessibilityId: "world_posture_expander",
                    onTap: { state.togglePostureExpanded() }
                )
                .frame(minHeight: max(48, CGFloat(state.posturePlan.expanderMinHeight)))
            }
            if state.hudChipVisible {
                hudChip
            }
        }
    }

    private func hudMenuItemLabel(for hud: WorldHudRef) -> String {
        var parts = [hud.label]
        if state.displayedHudId == hud.localId {
            parts.append("shown")
        }
        if state.isHudFront(hud.localId) {
            parts.append(L10n.World.hudFrontBadge.localized(in: locale))
        }
        return parts.joined(separator: " · ")
    }

    private var hudChip: some View {
        Menu {
            if state.mouselookHiddenNoticeVisible {
                Text(
                    ShowHudsInMouselookLabels
                        .localized(in: locale)
                        .hiddenNotice
                )
                .accessibilityIdentifier(
                    "world_hud_mouselook"
                        + "_hidden_notice"
                )
                Divider()
            }
            Button(action: { actions.onSetUserHudHidden(!state.userHudHidden) }, label: {
                Text(state.userHudHidden ? L10n.Shell.World.showHuds.key : L10n.Shell.World.hideHuds.key)
            })
            Divider()
            Button(action: { actions.onToggleHudLoupeMode() }, label: {
                Label(
                    state.hudLoupeModeEnabled
                        ? L10n.World.hudLoupeModeActive.key
                        : L10n.World.hudLoupeMode.key,
                    systemImage: "magnifyingglass.circle"
                )
            })
            .disabled(!state.hudSelectionEnabled || state.userHudHidden)
            Button(action: { actions.onToggleHudRecordMacroMode() }, label: {
                Label(
                    state.hudRecordMacroModeEnabled
                        ? L10n.World.hudRecordMacroActive.key
                        : L10n.World.hudRecordMacro.key,
                    systemImage: "pin.circle"
                )
            })
            .disabled(!state.hudSelectionEnabled || state.userHudHidden)
            Button(action: { actions.onToggleHudMacroStrip() }, label: {
                Label(
                    state.hudMacroStripVisible
                        ? L10n.World.hudMacroStripHide.key
                        : L10n.World.hudMacroStripShow.key,
                    systemImage: "rectangle.grid.1x2"
                )
            })
            .disabled(!state.hudSelectionEnabled || state.userHudHidden)
            Divider()
            Button(action: { actions.onSetShowAllHuds(!state.showAllHuds) }, label: {
                Text(state.showAllHuds ? "Show All HUDs · shown" : "Show All HUDs")
            })
            .disabled(!state.hudSelectionEnabled)
            Divider()
            ForEach(state.wornHuds) { hud in
                Button(action: { actions.onSelectHud(hud.localId) }, label: {
                    Text(hudMenuItemLabel(for: hud))
                })
                .disabled(!state.hudSelectionEnabled)
            }
            if state.hasMultipleVisibleHuds {
                let backgroundHuds = state.wornHuds.filter { state.canBringHudToFront($0.localId) }
                if !backgroundHuds.isEmpty {
                    Divider()
                    Section(L10n.World.hudBringToFront.key) {
                        ForEach(backgroundHuds) { hud in
                            Button(action: { actions.onBringHudToFront(hud.localId) }, label: {
                                Text(L10n.World.hudBringToFrontNamed.formatted(
                                    in: locale,
                                    ["name": hud.label]
                                ))
                            })
                            .disabled(!state.hudSelectionEnabled)
                        }
                    }
                }
            }
            Divider()
            Button(action: { actions.onSelectHud(nil) }, label: {
                Text(L10n.Shell.Common.none.key)
            })
            .disabled(!state.hudSelectionEnabled)
        } label: {
            ThemedHudChipLabel(
                label: "HUD",
                active: !state.userHudHidden && (state.displayedHudId != nil || state.showAllHuds),
                minHeight: 48
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("world_hud_button")
    }
}

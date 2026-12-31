// QuickPrefsViews.swift — Mirror cycle 344 (STAGED, not landed)
//
// Quick-Prefs drawer: the iOS translation of Android's
// `QuickPrefsDrawer.kt` (a60b1d1c, blob ace465e8…, 396 lines), the
// Firestorm-inspired in-world Quick Preferences panel. Title
// "Quick-Prefs", subtitle "Movement · Camera · Lighting · Graphics".
// Five sections, in Android's order: Presence, Movement & Controls,
// Camera Presets, Sky & Lighting, Graphics & Performance.
//
// iOS parameters (DIFFERENT PARAMETERS rule): there is NO 3D world
// viewport on iOS yet (ConnectedView still shows the placeholder),
// so the drawer mounts as a sheet from ConnectedView's "Quick-Prefs"
// button — it does NOT overlay a world view, and it is NOT gated on
// a context pick (no picks exist on iOS yet). When the Metal world
// view lands, the mount moves to the cockpit chip
// (`world_quick_prefs_chip`) and the sheet becomes the in-world
// panel; the five sections and their wiring do not change.
//
// Wiring — every control writes to an EXISTING iOS store or to a
// new bridge field defined in this cycle's SessionBridge patch:
//   Presence ....... 343-staged PresenceStatus + bridge.setPresenceStatus
//   Movement ....... 338-staged MovementPreferences (UserDefaults keys
//                     `movement_control_style` / `joystick_horizontal_mode`)
//   Always Run ..... bridge.quickPrefsAlwaysRun (session-only; the grid
//                     `setAlwaysRun` send needs a base verb — pending)
//   Flight Mode .... bridge.quickPrefsIsFlying (session-only UI state;
//                     the climb logic lives in WorldScreen on Android
//                     and has no iOS owner until the world view lands)
//   Hover Height ... bridge.quickPrefsHoverHeight (+ per-avatar persist;
//                     grid sync pending — no base verb)
//   Camera ......... bridge.applyQuickCameraPreset (Rear/Front/Side via
//                     the existing base preset names; Overhead and
//                     Mouselook record the highlight only — pending,
//                     see QuickCameraPreset)
//   Sky ............ bridge.applyQuickSkyPreset (records the selection;
//                     fixed-environment application needs a base verb)
//   Draw Distance .. bridge.drawDistance / setDrawDistance (Lod pattern)
//   Max Complexity . bridge.quickPrefsMaxAvatarComplexity (trunk key
//                     `max_avatar_complexity`, 5,000-ARC quantised)
//   Glow ........... bridge.glowOn / setGlowOn
//   Battery Saver .. bridge.graphicsRenderPreferences.batterySaverEnabled
//                     (effect already host-side: 50%–72% scale + 30 FPS)
//
// Traps carried from the parity spec (mirror-quickprefs-parity-spec.md):
// T1 Front/Side yaw ACCUMULATES on Android — iOS presets are
//    offset-based official preset files, so there is NO yaw to
//    accumulate; the deviation is recorded, not silently "fixed".
// T2 Reset != Rear: Reset applies the "Rear View" preset AND forces
//    the highlight to Rear (same fiction as Android).
// T4 Preset highlights are local fiction: `quickPrefsSkyPreset` /
//    `quickPrefsCameraPreset` are bridge session state, never read
//    back from the rig or the environment.
// T5 Draw-distance default is 128 m (NOT 160); the drawer slider
//    (64–256) is narrower than the persisted clamp (32–512).
// T6 Three hover dead-zones kept distinct: snap 0.015, reset-enable
//    0.004, host dead-zone 0.004.
// T7 Hover reset syncs immediately; slider drags debounce 220 ms
//    on the future grid-sync path (no grid verb yet — the debounce
//    belongs to that path, not to the persist).
// T9 The drawer does NOT edit Away/Busy auto-reply texts (343).
// T13 Battery Saver is a label + boolean here; the effect is host-side.
// T17 Complexity writes multiples of 5,000 only; display "Nk ARC".

import SwiftUI

// MARK: - Sky presets (spec §3.6 — Linkpoint-fixed values, NOT Linden EEP)

/// One Quick-Prefs sky preset. The numbers are copied verbatim from
/// the Android drawer (`applyQuickSkyPreset`): azimuth/elevation in
/// degrees, sunlight/ambient/blueHorizon/blueDensity as RGB triples,
/// hazeHorizon, starBrightness. Moon quaternion rule (Android
/// `buildPhototoolsSky`): azimuth + 180°, elevation negated.
enum QuickSkyPreset: String, CaseIterable, Equatable, Hashable {
    case region
    case midday
    case portrait
    case sunset
    case midnight

    var label: String {
        switch self {
        case .region: return "Region"
        case .midday: return "Midday"
        case .portrait: return "Portrait"
        case .sunset: return "Sunset"
        case .midnight: return "Midnight"
        }
    }

    /// Catalog key for the chip label (Android
    /// world_quick_prefs_sky_preset_*; identifiers and
    /// testTags stay English, session 1700).
    var labelKey: L10nKey {
        switch self {
        case .region:
            return L10n.World.quickPrefsSkyPresetRegion
        case .midday:
            return L10n.World.quickPrefsSkyPresetMidday
        case .portrait:
            return L10n.World.quickPrefsSkyPresetPortrait
        case .sunset:
            return L10n.World.quickPrefsSkyPresetSunset
        case .midnight:
            return L10n.World.quickPrefsSkyPresetMidnight
        }
    }

    func localizedLabel(in locale: Locale) -> String {
        localizedLabel { $0.localized(in: locale) }
    }

    func localizedLabel(
        resolve: (L10nKey) -> String
    ) -> String {
        let value = resolve(labelKey).trimmingCharacters(
            in: .whitespacesAndNewlines
        )
        guard !value.isEmpty,
              value != labelKey.rawValue,
              !value.contains("%"),
              !value.unicodeScalars.contains(where: {
                  CharacterSet.controlCharacters.contains($0)
              })
        else { return label }
        return value
    }

    /// Android testTag for the chip.
    var testTag: String { "quick_prefs_sky_\(rawValue)" }

    /// Sun azimuth in degrees. `nil` for Region — Region is a CLEAR,
    /// not a sky (spec §3.6, T11).
    var azimuthDegrees: Double? {
        switch self {
        case .region: return nil
        case .midday: return 20.0
        case .portrait: return 42.0
        case .sunset: return 265.0
        case .midnight: return 180.0
        }
    }

    /// Sun elevation in degrees. `nil` for Region.
    var elevationDegrees: Double? {
        switch self {
        case .region: return nil
        case .midday: return 76.0
        case .portrait: return 52.0
        case .sunset: return 6.0
        case .midnight: return -28.0
        }
    }

    /// Moon azimuth = sun azimuth + 180° (nil for Region).
    var moonAzimuthDegrees: Double? {
        azimuthDegrees.map { $0 + 180.0 }
    }

    /// Moon elevation = −sun elevation (nil for Region).
    var moonElevationDegrees: Double? {
        elevationDegrees.map { -$0 }
    }

    var sunlightRGB: (Double, Double, Double)? {
        switch self {
        case .region: return nil
        case .midday: return (0.95, 0.96, 1.00)
        case .portrait: return (0.92, 0.91, 0.90)
        case .sunset: return (0.98, 0.44, 0.24)
        case .midnight: return (0.08, 0.10, 0.16)
        }
    }

    var ambientRGB: (Double, Double, Double)? {
        switch self {
        case .region: return nil
        case .midday: return (0.32, 0.34, 0.38)
        case .portrait: return (0.56, 0.56, 0.58)
        case .sunset: return (0.22, 0.16, 0.22)
        case .midnight: return (0.08, 0.10, 0.16)
        }
    }

    var blueHorizonRGB: (Double, Double, Double)? {
        switch self {
        case .region: return nil
        case .midday: return (0.45, 0.56, 0.78)
        case .portrait: return (0.62, 0.72, 0.86)
        case .sunset: return (0.84, 0.34, 0.28)
        case .midnight: return (0.06, 0.09, 0.18)
        }
    }

    var blueDensityRGB: (Double, Double, Double)? {
        switch self {
        case .region: return nil
        case .midday: return (0.22, 0.48, 0.84)
        case .portrait: return (0.28, 0.46, 0.72)
        case .sunset: return (0.22, 0.24, 0.48)
        case .midnight: return (0.04, 0.07, 0.16)
        }
    }

    var hazeHorizon: Double? {
        switch self {
        case .region: return nil
        case .midday: return 0.14
        case .portrait: return 0.12
        case .sunset: return 0.46
        case .midnight: return 0.20
        }
    }

    var starBrightness: Double? {
        switch self {
        case .region: return nil
        case .midday: return 0.0
        case .portrait: return 0.0
        case .sunset: return 120.0
        case .midnight: return 500.0
        }
    }
}

// MARK: - Camera presets (spec §3.5)

/// One Quick-Prefs camera preset. Android's numbers are yaw/pitch/
/// distance on `CameraRig`; iOS has no rig — its presets are
/// offset-based official preset files (`CameraPresetValue`), so
/// Rear/Front/Side translate to the existing built-in preset NAMES
/// and the Android rig numbers are recorded here only as the
/// reference the translation came from. T1: iOS has no yaw to
/// accumulate (Front/Side are absolute preset selections here).
/// Overhead has NO iOS built-in preset and Mouselook has NO bridge
/// mode setter — both record the highlight only until the camera
/// leg lands (see `bridge.applyQuickCameraPreset`).
enum QuickCameraPreset: String, CaseIterable, Equatable, Hashable {
    case rear
    case front
    case side
    case overhead
    case mouselook

    var label: String {
        switch self {
        case .rear: return "Rear"
        case .front: return "Front"
        case .side: return "Side"
        case .overhead: return "Overhead"
        case .mouselook: return "Mouselook"
        }
    }

    /// Android testTag for the chip.
    var testTag: String { "quick_prefs_cam_\(rawValue)" }

    /// The iOS built-in preset name this chip applies, if one exists.
    var iosPresetName: String? {
        switch self {
        case .rear: return "Rear View"
        case .front: return "Front View"
        case .side: return "Side View"
        case .overhead, .mouselook: return nil
        }
    }

    /// Android rig numbers (spec §3.5) — reference only; the iOS
    /// preset files carry their own offsets.
    /// (pitch, distance) — yaw is unchanged (Rear/Overhead) or
    /// relative (Front +π, Side +π/2, accumulating — T1).
    var androidRig: (pitch: Float, distance: Float)? {
        switch self {
        case .rear: return (0.28, 6.5)
        case .front: return (0.14, 3.8)
        case .side: return (0.18, 4.6)
        case .overhead: return (1.15, 12.0)
        case .mouselook: return nil
        }
    }
}

// MARK: - Pure drawer math (spec §3.4, §3.7 — test vectors V7, V8, V17, V18)

/// The drawer's pure numbers, kept free of the bridge so the test
/// target can pin them without a session.
enum QuickPrefsMath {
    /// Hover-height clamp, metres (single source of truth in `HoverHeightSyncPolicy`).
    static let hoverMin: Float = HoverHeightSyncPolicy.hoverMin
    static let hoverMax: Float = HoverHeightSyncPolicy.hoverMax
    /// Hover fine stepper adjustment, metres (±0.01 m).
    static let hoverStepMeters: Float = 0.01
    /// Slider snap dead-zone: |v| < 0.015 snaps to 0 (T6).
    static let hoverSnapEpsilon: Float = 0.015
    /// Reset-button enable + host dead-zone: |v| > 0.004 (T6).
    static let hoverResetEpsilon: Float = 0.004
    /// Draw-distance slider range (spec §3.7) — narrower than the
    /// persisted clamp 32–512 (T5).
    static let drawDistanceMin: Float = 64
    static let drawDistanceMax: Float = 256
    /// Draw-distance default 128 m (T5 — NOT 160).
    static let drawDistanceDefault: Float = 128
    /// Max-complexity slider range + default (spec §3.7).
    static let complexityMin: Int = 20_000
    static let complexityMax: Int = 350_000
    static let complexityDefault: Int = 120_000
    /// Complexity quantisation step (T17).
    static let complexityStep: Int = 5_000

    /// Clamp a hover height value to `[hoverMin, hoverMax]`, rejecting non-finite inputs.
    static func clampedHover(_ value: Float) -> Float? {
        HoverHeightSyncPolicy.clampedHover(value)
    }

    /// Parse a user-entered hover height in metres, returning `nil` for invalid or non-finite text.
    static func parseHoverInput(_ text: String) -> Float? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let parsed = Float(trimmed) else { return nil }
        return clampedHover(parsed)
    }

    /// Format a hover height for direct numeric entry (millimeter precision).
    static func formatHoverInput(_ value: Float) -> String {
        let clamped = clampedHover(value) ?? 0
        return String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), clamped)
    }

    /// Snap a hover slider value: |v| < 0.015 → 0, else v (V7).
    /// Clamp is applied by the caller (bridge) before this.
    static func snapHover(_ value: Float) -> Float {
        guard value.isFinite else { return 0 }
        return abs(value) < hoverSnapEpsilon ? 0 : value
    }

    /// Whether the Hover Reset button is enabled (V7): |h| > 0.004.
    static func isHoverResetEnabled(_ hoverHeight: Float) -> Bool {
        abs(hoverHeight) > hoverResetEpsilon
    }

    /// Hover label: "Hover Height · +0.25 m" (V8, "%+.2f m"
    /// in the active UI locale since s2036; the editable
    /// hover field stays en_US_POSIX via formatHoverInput).
    static func hoverLabel(
        _ value: Float, locale: Locale = .current
    ) -> String {
        let finite = value.isFinite ? value : 0
        return String(
            format: "Hover Height · %+.2f m", locale: locale, finite
        )
    }

    /// Locale-grouped integer (Android LocaleFormatters
    /// .formatInteger, eaa345cd): "2,000" en_US, "2.000"
    /// de_DE. Slider readouts take the active UI locale;
    /// editable bound-number fields stay en_US_POSIX so
    /// typed values remain parseable (formatHoverInput).
    static func groupedInteger(_ value: Int, locale: Locale) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.locale = locale
        formatter.usesGroupingSeparator = true
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 0
        return formatter.string(from: NSNumber(value: value))
            ?? String(value)
    }

    /// Multiplier readout (Android formatMultiplier):
    /// "1.50x" en_US, "1,50x" de_DE. Non-finite slider
    /// values degrade to zero rather than printing NaN.
    static func multiplierLabel(_ value: Double, locale: Locale) -> String {
        let finite = value.isFinite ? value : 0
        return String(format: "%.2fx", locale: locale, finite)
    }

    /// Multiplier range readout: "0.5-4.0x" with the
    /// locale decimal separator (en dash in output).
    static func multiplierRangeLabel(
        _ minValue: Double, _ maxValue: Double, locale: Locale
    ) -> String {
        let low = minValue.isFinite ? minValue : 0
        let high = maxValue.isFinite ? maxValue : 0
        let lowText = String(format: "%.1f", locale: locale, low)
        let highText = String(format: "%.1fx", locale: locale, high)
        return lowText + "\u{2013}" + highText
    }

    /// Percent readout from a fraction, grouped integer
    /// percent (Android physics-percent form): 0.72 ->
    /// "72%", 12.5 -> "1,250%" en_US.
    static func percentLabel(_ fraction: Double, locale: Locale) -> String {
        let finite = fraction.isFinite ? fraction : 0
        let percent = Int((finite * 100).rounded())
        return groupedInteger(percent, locale: locale) + "%"
    }

    /// Draw-distance display: rounded metres, grouped,
    /// "129 m" (V17; locale-aware since s2035).
    static func drawDistanceLabel(
        _ metres: Float, locale: Locale = .current
    ) -> String {
        let finite = metres.isFinite ? metres : 0
        let rounded = Int(finite.rounded())
        return groupedInteger(rounded, locale: locale) + " m"
    }

    /// Draw-distance range readout: "64-256 m" (en dash).
    static func drawDistanceRangeLabel(
        _ minMetres: Float, _ maxMetres: Float, locale: Locale
    ) -> String {
        let low = drawDistanceLabel(minMetres, locale: locale)
        let high = drawDistanceLabel(maxMetres, locale: locale)
        let lowValue = String(low.dropLast(2))
        return lowValue + "\u{2013}" + high
    }

    /// Quantise a complexity slider value to 5,000-ARC steps (V18).
    /// 122,000 → 120,000; 123,000 → 125,000; 122,500 ties up → 125,000.
    static func quantiseComplexity(_ value: Float) -> Int {
        let steps = (value / Float(complexityStep)).rounded()
        return Int(steps) * complexityStep
    }

    /// Complexity display: "120k ARC" (V18), grouped
    /// thousands-of-ARC in the active locale (s2035).
    static func complexityLabel(
        _ arc: Int, locale: Locale = .current
    ) -> String {
        let thousands = Int((Float(arc) / 1_000).rounded())
        return groupedInteger(thousands, locale: locale) + "k ARC"
    }

    /// Complexity range readout: "20k-350k ARC" (en dash).
    static func complexityRangeLabel(
        _ minArc: Int, _ maxArc: Int, locale: Locale
    ) -> String {
        let low = complexityLabel(minArc, locale: locale)
        let high = complexityLabel(maxArc, locale: locale)
        let lowValue = String(low.dropLast(4))
        return lowValue + "\u{2013}" + high
    }
}

#if !SWIFT_PACKAGE && canImport(SwiftUI)

    // MARK: - The drawer view

    /// Quick-Prefs — the in-world Quick Preferences panel as a sheet.
    ///
    /// Mount: ConnectedView's "Quick-Prefs" button (no world viewport
    /// exists yet). The sheet is the whole drawer; the close button is
    /// the navigation-bar Done item (iOS chrome supplies the dismissal
    /// Android's `tool_panel_close` provides — T20 records that Android
    /// has no swipe/outside-tap dismissal, and neither is invented here).
    struct QuickPrefsView: View {
        var embeddedInNavigationStack: Bool = false
        @Environment(SocialChatStore.self) private var socialChatStore
        @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
        @Environment(VoiceStore.self) private var voiceStore
        @Environment(AutomationCoordinator.self) private var automationCoordinator
        @Environment(\.dismiss) private var dismiss
        @Environment(\.locale) private var locale
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.linkpointTheme) private var theme
        @Environment(\.linkpointHighContrast) private var highContrast
        @Environment(\.linkpointColourblindPreset) private var colourblindPreset

        // Movement chips read the 338-staged store directly (the store
        // is the source of truth; the bridge does not mirror it).
        @State private var movementStyle: MovementControlStyle = MovementPreferences.controlStyle()
        @State private var joystickAxis: JoystickHorizontalMode = MovementPreferences.horizontalMode()
        @State private var gyroPrefs: GyroCameraPreferences = GyroCameraPreferences.load()
        @State private var hudLayout: HudOverlayLayoutSettings = Self.loadHudOverlayLayout()
        @State private var hudVisibility: HudClusterVisibilitySettings =
            Self.loadHudClusterVisibility()
        // Slider drafts (the LodSettingsView pattern): the slider binds
        // to the draft and commits on edit end.
        @State private var hoverDraft: Float = 0
        @State private var hoverInputText: String = "0.000"
        @State private var drawDistanceDraft: Float = QuickPrefsMath.drawDistanceDefault
        @State private var complexityDraft: Float = Float(QuickPrefsMath.complexityDefault)
        @State private var showAutomationStudio: Bool = false
        @State private var showAvatarRenderExceptions: Bool = false
        /// Privacy Shield manual toggle (Android
        /// QuickPrefsDrawer; persisted key shared with
        /// LinkpointApp, capture never persisted).
        @AppStorage(PrivacyShieldState.manualDefaultsKey)
        private var privacyShieldManualEnabled = false
        /// Always-show-friends ARC exemption (Android
        /// QuickPrefsDrawer quick_prefs_always_show_
        /// friends; shared pref, default off).
        @AppStorage(AlwaysShowFriendsLabels.defaultsKey)
        private var alwaysShowFriends =
            AlwaysShowFriendsLabels.defaultEnabled
        @State private var privacyShieldScreenCaptured = false

        private static func loadHudOverlayLayout() -> HudOverlayLayoutSettings {
            let defaults = UserDefaults.standard
            let scale = defaults.object(forKey: HudOverlayLayoutPolicy.scaleKey) != nil
                ? defaults.double(forKey: HudOverlayLayoutPolicy.scaleKey)
                : HudOverlayLayoutSettings.defaultGlobalScale
            return HudOverlayLayoutSettings(
                globalScale: scale,
                horizontalPadding: defaults.double(forKey: HudOverlayLayoutPolicy.horizontalPaddingKey),
                topPadding: defaults.double(forKey: HudOverlayLayoutPolicy.topPaddingKey),
                bottomPadding: defaults.double(forKey: HudOverlayLayoutPolicy.bottomPaddingKey)
            ).normalized
        }

        private func saveHudOverlayLayout(_ next: HudOverlayLayoutSettings) {
            let plan = HudOverlayLayoutPolicy.updatePlan(
                current: hudLayout,
                next: next,
                sceneActive: true
            )
            hudLayout = plan.settings
            guard plan.persist else { return }
            let defaults = UserDefaults.standard
            defaults.set(plan.settings.globalScale, forKey: HudOverlayLayoutPolicy.scaleKey)
            defaults.set(plan.settings.horizontalPadding, forKey: HudOverlayLayoutPolicy.horizontalPaddingKey)
            defaults.set(plan.settings.topPadding, forKey: HudOverlayLayoutPolicy.topPaddingKey)
            defaults.set(plan.settings.bottomPadding, forKey: HudOverlayLayoutPolicy.bottomPaddingKey)
        }

        private static func loadHudClusterVisibility()
            -> HudClusterVisibilitySettings {
            let defaults = UserDefaults.standard
            return HudClusterVisibilityPolicy.decode { key in
                defaults.object(forKey: key) as? Bool
            }
        }

        private func saveHudClusterVisibility(
            _ next: HudClusterVisibilitySettings
        ) {
            guard next != hudVisibility else { return }
            hudVisibility = next
            let defaults = UserDefaults.standard
            defaults.set(
                next.showTopEssentialsBar,
                forKey: HudClusterVisibilityPolicy
                    .topEssentialsBarKey
            )
            defaults.set(
                next.showMovementPad,
                forKey: HudClusterVisibilityPolicy
                    .movementPadKey
            )
            defaults.set(
                next.showActionCluster,
                forKey: HudClusterVisibilityPolicy
                    .actionClusterKey
            )
            defaults.set(
                next.showBottomChatBar,
                forKey: HudClusterVisibilityPolicy
                    .bottomChatBarKey
            )
            defaults.set(
                next.showMiniMap,
                forKey: HudClusterVisibilityPolicy
                    .miniMapKey
            )
            defaults.set(
                next.performanceMonitorEnabled,
                forKey: HudClusterVisibilityPolicy
                    .performanceMonitorKey
            )
            defaults.set(
                next.showRenderStats,
                forKey: HudClusterVisibilityPolicy
                    .renderStatsKey
            )
            defaults.set(
                next.showLagMeter,
                forKey: HudClusterVisibilityPolicy
                    .lagMeterKey
            )
        }

        var body: some View {
            Group {
                if embeddedInNavigationStack {
                    scrollContent
                        .linkpointSheetChrome(
                            title: L10n.Shell.Connected.quickPrefs,
                            embeddedInNavigationStack: true,
                            showsDismissButton: false
                        )
                } else {
                    scrollContent
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button(L10n.Shell.Common.done.key) {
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
                                    dismiss()
                                }
                                .accessibilityIdentifier("tool_panel_close")
                            }
                        }
                        .linkpointSheetChrome(
                            title: L10n.Shell.Connected.quickPrefs,
                            embeddedInNavigationStack: false,
                            showsDismissButton: false
                        )
                }
            }
            .accessibilityIdentifier("world_quick_prefs_drawer")
            .sheet(isPresented: $showAutomationStudio) {
                RoutinesAndRulesView()
            }
            .sheet(isPresented: $showAvatarRenderExceptions) {
                AvatarRenderExceptionsSheetView()
            }
            .onAppear {
                movementStyle = MovementPreferences.controlStyle()
                joystickAxis = MovementPreferences.horizontalMode()
                gyroPrefs = GyroCameraPreferences.load()
                hudLayout = Self.loadHudOverlayLayout()
                hudVisibility = Self.loadHudClusterVisibility()
                hoverDraft = renderingSettingsStore.quickPrefsHoverHeight
                hoverInputText = QuickPrefsMath.formatHoverInput(hoverDraft)
                drawDistanceDraft = Float(renderingSettingsStore.drawDistance)
                complexityDraft = Float(renderingSettingsStore.quickPrefsMaxAvatarComplexity)
            }
        }

        private var scrollContent: some View {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    quickRoutinesSection
                    Divider()
                    presenceSection
                    Divider()
                    privacyShieldSection
                    Divider()
                    commuteReadoutSection
                    Divider()
                    movementSection
                    Divider()
                    cameraSection
                    Divider()
                    hudLayoutSection
                    Divider()
                    skySection
                    Divider()
                    graphicsSection
                }
                .padding()
            }
            .linkpointScreenSurface()
            .linkpointFont(.body)
            .navigationTitle(L10n.Shell.Connected.quickPrefs.key)
            #if canImport(UIKit)
                .navigationBarTitleDisplayMode(.inline)
            #endif
        }

        // MARK: Privacy Shield (session 1786)

        private var privacyShieldState: PrivacyShieldState {
            PrivacyShieldState(
                manualEnabled: privacyShieldManualEnabled,
                screenRecordingActive: privacyShieldScreenCaptured
            )
        }

        private func refreshPrivacyShieldCapture() {
            #if os(iOS) && canImport(UIKit)
                privacyShieldScreenCaptured =
                    UIScreen.main.isCaptured
            #endif
        }

        private var privacyShieldSection: some View {
            let state = privacyShieldState
            return VStack(alignment: .leading, spacing: 8) {
                AccessibleSwitchRow(
                    title: PrivacyShieldToggleLabels
                        .title(in: locale),
                    isOn: Binding(
                        get: {
                            PrivacyShieldToggleLabels
                                .isChecked(state)
                        },
                        set: {
                            privacyShieldManualEnabled = $0
                        }
                    ),
                    summary: PrivacyShieldToggleLabels
                        .summary(state, in: locale),
                    enabled: PrivacyShieldToggleLabels
                        .isEnabled(state),
                    accessibilityIdentifier: "quick_prefs_privacy_shield"
                )
                .frame(minHeight: 48)
            }
            .onAppear { refreshPrivacyShieldCapture() }
            #if os(iOS) && canImport(UIKit)
                .onReceive(
                    NotificationCenter.default.publisher(
                        for: UIScreen
                            .capturedDidChangeNotification
                    )
                ) { _ in
                    refreshPrivacyShieldCapture()
                }
            #endif
        }

        // MARK: Commute Spoken Readout

        private var commuteReadoutSection: some View {
            let settings = voiceStore.soundAudioSettings
            let readoutState = voiceStore.spokenReadoutState

            return VStack(alignment: .leading, spacing: 8) {
                AccessibleSectionHeader(L10n.Shell.QuickPrefs.commuteReadout.localized(in: locale))

                AccessibleSwitchRow(
                    title: L10n.Shell.QuickPrefs.spokenReadoutToggle.localized(in: locale),
                    summary: L10n.Shell.Sound.spokenReadoutSummary.localized(in: locale),
                    isOn: Binding(
                        get: { settings.spokenReadoutEnabled },
                        set: { voiceStore.setSpokenReadoutEnabled($0) }
                    )
                )
                .accessibilityIdentifier("quick_prefs_spoken_readout_toggle")

                if settings.spokenReadoutEnabled {
                    HStack(spacing: 8) {
                        Button {
                            voiceStore.skipSpokenReadout()
                        } label: {
                            Label(L10n.Shell.Sound.spokenReadoutSkip.key, systemImage: "forward.end.fill")
                                .linkpointFont(.footnote, weight: .semibold)
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .disabled(!readoutState.isSpeaking && readoutState.queueDepth == 0)
                        .accessibilityIdentifier("quick_prefs_spoken_readout_skip")

                        Button {
                            voiceStore.toggleSpokenReadoutMuted()
                        } label: {
                            Label(
                                readoutState.isMuted
                                    ? L10n.Shell.Sound.spokenReadoutUnmute.key
                                    : L10n.Shell.Sound.spokenReadoutMute.key,
                                systemImage: readoutState.isMuted ? "speaker.wave.2.fill" : "speaker.slash.fill"
                            )
                            .linkpointFont(.footnote, weight: .semibold)
                            .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .tint(
                            readoutState.isMuted
                                ? theme.statusColor(
                                    .warning,
                                    colourblindPreset: colourblindPreset,
                                    highContrast: highContrast
                                )
                                : .accentColor
                        )
                        .accessibilityIdentifier("quick_prefs_spoken_readout_mute")
                    }
                }
            }
        }

        // MARK: Quick Routines & Automation Studio

        private var quickRoutinesSection: some View {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    AccessibleSectionHeader("Quick Routines")
                    Spacer()
                    Button {
                        showAutomationStudio = true
                    } label: {
                        Label(L10n.Shell.Ui.routinesAndRules.key, systemImage: "slider.horizontal.3")
                            .linkpointFont(.footnote, weight: .semibold)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .linkpointTouchTarget(minWidth: 48, minHeight: 48)
                    .accessibilityLabel(L10n.Shell.Ui.openRoutinesAndAutoRulesStudio.key)
                    .accessibilityIdentifier("quick_routines_manage_button")
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(automationCoordinator.allRoutines) { routine in
                            let isRunningThis = automationCoordinator.routineStatus.runningRoutineId == routine.id
                            Button {
                                if isRunningThis {
                                    automationCoordinator.stopActiveRoutine()
                                } else {
                                    _ = automationCoordinator.runRoutine(routine)
                                }
                            } label: {
                                HStack(spacing: 6) {
                                    Image(systemName: isRunningThis ? "stop.fill" : routine.icon.systemImage)
                                        .linkpointFont(.footnote)
                                        .accessibilityHidden(true)
                                    Text(isRunningThis ? "Stop \(routine.name)" : routine.name)
                                        .linkpointFont(.footnote, weight: .semibold)
                                        .lineLimit(1)
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .linkpointTouchTarget(minWidth: 48, minHeight: 48)
                            .tint(isRunningThis ? theme.statusColor(.error, colourblindPreset: colourblindPreset, highContrast: highContrast) : nil)
                            .disabled(
                                automationCoordinator.isKillSwitchEngaged
                                    || (automationCoordinator.routineStatus.isRunning && !isRunningThis)
                            )
                            .accessibilityLabel(isRunningThis ? "Stop routine \(routine.name)" : "Run routine \(routine.name)")
                            .accessibilityHint(routine.summary)
                            .accessibilityIdentifier("quick_routine_chip_\(routine.id)")
                        }
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("quick_routines_section")
        }

        // MARK: Presence (spec §2.1, 343-staged)

        private var presenceSection: some View {
            VStack(alignment: .leading, spacing: 8) {
                AccessibleSectionHeader(L10n.Shell.QuickPrefs.presence.localized(in: locale))
                HStack(spacing: 8) {
                    ForEach(PresenceStatus.allCases, id: \.self) { status in
                        Button(status.shortLabel) {
                            socialChatStore.setPresenceStatus(status)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .linkpointTouchTarget()
                        .tint(socialChatStore.presenceConfig.status == status ? .accentColor : nil)
                        .themedButtonStateSemantics(
                            .make(selected: socialChatStore.presenceConfig.status == status, role: .radioButton)
                        )
                        .accessibilityIdentifier("quick_prefs_presence_\(status.rawValue.lowercased())")
                    }
                }
                // T9: the drawer flips status only — the Away/Busy
                // auto-reply texts live in PresenceSettingsView (343).
                Text(L10n.Shell.QuickPrefs.statusOnlyAutoReplyTexts.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
            }
        }

        // MARK: Movement & Controls (spec §2.2, 338-staged)

        private var movementSection: some View {
            VStack(alignment: .leading, spacing: 8) {
                AccessibleSectionHeader(L10n.Shell.QuickPrefs.movementControls.localized(in: locale))
                HStack(spacing: 8) {
                    ForEach(MovementControlStyle.allCases, id: \.self) { style in
                        Button(style.shortLabel) {
                            movementStyle = style
                            renderingSettingsStore.setMovementControlStyle(style)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                        .linkpointTouchTarget()
                        .tint(movementStyle == style ? .accentColor : nil)
                        .themedButtonStateSemantics(
                            .make(selected: movementStyle == style, role: .radioButton)
                        )
                        .accessibilityIdentifier(style == .dpad ? "quick_prefs_move_dpad" : "quick_prefs_move_joystick")
                    }
                }
                // V4: the axis row renders ONLY while Joystick is selected.
                if movementStyle == .joystick {
                    HStack(spacing: 8) {
                        ForEach(JoystickHorizontalMode.allCases, id: \.self) { mode in
                            Button(mode.label) {
                                joystickAxis = mode
                                MovementPreferences.setHorizontalMode(mode)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .linkpointTouchTarget()
                            .tint(joystickAxis == mode ? .accentColor : nil)
                            .themedButtonStateSemantics(
                                .make(selected: joystickAxis == mode, role: .radioButton)
                            )
                            .accessibilityIdentifier(mode == .turn ? "quick_prefs_stick_turn" : "quick_prefs_stick_strafe")
                        }
                    }
                }
                AccessibleSwitchRow(
                    title: L10n.Shell.QuickPrefs.alwaysRun.localized(in: locale),
                    isOn: Binding(
                        get: { renderingSettingsStore.quickPrefsAlwaysRun },
                        set: { renderingSettingsStore.setQuickPrefsAlwaysRun($0) }
                    ),
                    accessibilityIdentifier: "quick_prefs_always_run"
                )
                // Session 1534: the rejected-enable notice was
                // stored on the rendering store but shown
                // nowhere; surface it under its toggle.
                if renderingSettingsStore.rlvaRunSitNotice != nil {
                    Text(
                        RlvaRunSitLockPolicy
                            .localizedAlwaysRunRestrictedNotice(
                                locale: locale
                            )
                    )
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier(
                        "quick_prefs_always_run_notice"
                    )
                }
                AccessibleSwitchRow(
                    title: L10n.Shell.QuickPrefs.flightMode.localized(in: locale),
                    isOn: Binding(
                        get: { renderingSettingsStore.quickPrefsIsFlying },
                        set: { renderingSettingsStore.setQuickPrefsFlying($0) }
                    ),
                    accessibilityIdentifier: "quick_prefs_fly"
                )
                // Hover Height (spec §3.4): 6 m slider, ±0.01 m fine steppers, direct numeric entry, and Reset.
                AccessibleLabeledSlider(
                    label: L10n.Shell.Ui.hoverHeight.localized(in: locale),
                    value: $hoverDraft,
                    range: QuickPrefsMath.hoverMin ... QuickPrefsMath.hoverMax,
                    accessibilityIdentifier: "quick_prefs_hover_slider",
                    onEditingChanged: { editing in
                        if !editing {
                            // Commit on edit end (the LodSettingsView
                            // pattern): snap, then persist. T7: the
                            // 220 ms debounce belongs to the future
                            // grid-sync path, not to this persist.
                            let snapped = QuickPrefsMath.snapHover(hoverDraft)
                            hoverDraft = snapped
                            hoverInputText = QuickPrefsMath.formatHoverInput(snapped)
                            renderingSettingsStore.setQuickPrefsHoverHeight(snapped, syncImmediately: false)
                        }
                    },
                    formatValue: { AccessibleControlsDefaults.formatSignedMeters(Double($0), locale: locale) }
                )
                HStack(spacing: 8) {
                    Button {
                        if let next = QuickPrefsMath.clampedHover(hoverDraft - QuickPrefsMath.hoverStepMeters) {
                            hoverDraft = next
                            hoverInputText = QuickPrefsMath.formatHoverInput(next)
                            renderingSettingsStore.setQuickPrefsHoverHeight(next, syncImmediately: true)
                        }
                    } label: {
                        Image(systemName: "minus")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .linkpointTouchTarget()
                    .accessibilityLabel("\(L10n.Shell.Ui.hoverHeight.localized(in: locale)) -0.01 m")
                    .accessibilityIdentifier("quick_prefs_hover_minus")

                    // Bevel per-field adoption
                    // (s2225): the quick prefs
                    // hover height well takes
                    // the s2157
                    // AccessibleLabeledTextField
                    // opt-in (sunken, rimless,
                    // bevelEnabled true, no
                    // disabled gate on the
                    // field itself), host on the
                    // field control, caption
                    // label outside the
                    // overlay, per field not to
                    // the form body. The s2063
                    // gate keeps
                    // non-skeuomorph packs
                    // unchanged (host nil on
                    // shipped packs, G-544-1);
                    // the overlay is decorative
                    // and hit-test-transparent,
                    // label, binding, prompt
                    // and identifier untouched.
                    AccessibleLabeledTextField(
                        L10n.Shell.Ui.hoverHeight.localized(in: locale),
                        text: $hoverInputText,
                        prompt: "0.000",
                        accessibilityIdentifier: "quick_prefs_hover_input",
                        bevelEnabled: true,
                        bevelIsRectangular: theme.layout.cornerSmall == 0,
                        bevelCornerSmallPt: theme.layout.cornerSmall
                    )
                    .textFieldStyle(.roundedBorder)
                    .onSubmit {
                        commitQuickPrefsHoverInput()
                    }

                    Button {
                        if let next = QuickPrefsMath.clampedHover(hoverDraft + QuickPrefsMath.hoverStepMeters) {
                            hoverDraft = next
                            hoverInputText = QuickPrefsMath.formatHoverInput(next)
                            renderingSettingsStore.setQuickPrefsHoverHeight(next, syncImmediately: true)
                        }
                    } label: {
                        Image(systemName: "plus")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .linkpointTouchTarget()
                    .accessibilityLabel("\(L10n.Shell.Ui.hoverHeight.localized(in: locale)) +0.01 m")
                    .accessibilityIdentifier("quick_prefs_hover_plus")

                    Button(L10n.Shell.QuickPrefs.reset000m.key) {
                        hoverDraft = 0
                        hoverInputText = QuickPrefsMath.formatHoverInput(0)
                        renderingSettingsStore.setQuickPrefsHoverHeight(0, syncImmediately: true)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .linkpointTouchTarget()
                    .disabled(!QuickPrefsMath.isHoverResetEnabled(hoverDraft))
                    .accessibilityIdentifier("quick_prefs_hover_reset")
                    .accessibilityHint(L10n.Shell.Ui.resetsAvatarHoverHeightTo0.key)
                }
            }
        }

        private func commitQuickPrefsHoverInput() {
            guard let parsed = QuickPrefsMath.parseHoverInput(hoverInputText) else {
                hoverInputText = QuickPrefsMath.formatHoverInput(hoverDraft)
                return
            }
            hoverDraft = parsed
            hoverInputText = QuickPrefsMath.formatHoverInput(parsed)
            renderingSettingsStore.setQuickPrefsHoverHeight(parsed, syncImmediately: true)
        }

        // MARK: Camera Presets (spec §2.3, §3.5)

        private var cameraSection: some View {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    AccessibleSectionHeader(L10n.Shell.QuickPrefs.cameraPresets.localized(in: locale))
                    Spacer()
                    Button(L10n.Shell.Common.reset.key) {
                        // T2: Reset is NOT Rear — it applies the Rear
                        // View preset and forces the highlight to Rear.
                        _ = renderingSettingsStore.applyQuickCameraPreset(.rear)
                        renderingSettingsStore.quickPrefsCameraPreset = .rear
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .linkpointTouchTarget()
                    .accessibilityIdentifier("quick_prefs_cam_reset")
                }
                // Chips scroll horizontally (Android: 6 pt spacing).
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(QuickCameraPreset.allCases, id: \.self) { preset in
                            Button(preset.label) {
                                _ = renderingSettingsStore.applyQuickCameraPreset(preset)
                                // T4: the highlight is local state, never
                                // read back from the rig.
                                renderingSettingsStore.quickPrefsCameraPreset = preset
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .linkpointTouchTarget()
                            .tint(renderingSettingsStore.quickPrefsCameraPreset == preset ? .accentColor : nil)
                            .themedButtonStateSemantics(
                                .make(selected: renderingSettingsStore.quickPrefsCameraPreset == preset, role: .radioButton)
                            )
                            .accessibilityIdentifier(preset.testTag)
                        }
                    }
                }
                // Overhead / Mouselook have no iOS application path yet —
                // say so in the UI rather than shipping a silent no-op.
                if renderingSettingsStore.quickPrefsCameraPreset == .overhead || renderingSettingsStore.quickPrefsCameraPreset == .mouselook {
                    Text(L10n.Shell.QuickPrefs.thisPresetIsRecordedFor.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }

                AccessibleSwitchRow(
                    title: L10n.Shell.QuickPrefs.disableCameraConstraints.localized(in: locale),
                    isOn: Binding(
                        get: { renderingSettingsStore.disableCameraConstraints },
                        set: { renderingSettingsStore.setDisableCameraConstraints($0) }
                    ),
                    accessibilityIdentifier: "quick_prefs_disable_camera_constraints"
                )

                AccessibleSwitchRow(
                    title: L10n.Shell.QuickPrefs.handheldGyroLook.localized(in: locale),
                    isOn: Binding(
                        get: { gyroPrefs.enabled },
                        set: { enabled in
                            gyroPrefs.enabled = enabled
                            gyroPrefs.save()
                        }
                    ),
                    accessibilityIdentifier: "quick_prefs_gyro_toggle"
                )

                if gyroPrefs.enabled {
                    AccessibleLabeledSlider(
                        label: L10n.Shell.QuickPrefs.gyroSensitivity.localized(in: locale),
                        value: Binding(
                            get: { Float(gyroPrefs.sensitivity) },
                            set: { raw in
                                gyroPrefs.sensitivity = GyroCameraPolicy.validatedSensitivity(Double(raw))
                            }
                        ),
                        range: Float(GyroCameraPolicy.minSensitivity) ... Float(GyroCameraPolicy.maxSensitivity),
                        accessibilityIdentifier: "quick_prefs_gyro_sensitivity",
                        onEditingChanged: { editing in
                            if !editing {
                                gyroPrefs.save()
                            }
                        },
                        formatValue: { QuickPrefsMath.multiplierLabel(Double($0), locale: locale) }
                    )
                }
            }
        }

        // MARK: HUD Overlay Layout (cycle 583)

        private var hudLayoutSection: some View {
            let plan = HudOverlayLayoutPolicy.controlsPlan(
                settings: hudLayout,
                reduceMotion: reduceMotion
            )
            return VStack(alignment: .leading, spacing: 8) {
                HStack {
                    AccessibleSectionHeader("HUD Overlay Layout")
                    if plan.showsCustomBadge {
                        Text(L10n.Shell.QuickPrefs.customBadge.key)
                            .linkpointFont(.caption2, weight: .semibold)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(.secondary.opacity(0.2), in: Capsule())
                            .accessibilityIdentifier("quick_prefs_hud_custom_badge")
                    }
                    Spacer()
                    Button(L10n.Shell.Common.reset.key) {
                        saveHudOverlayLayout(.default)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .linkpointTouchTarget(
                        minWidth: CGFloat(plan.minimumTargetPoints),
                        minHeight: CGFloat(plan.minimumTargetPoints)
                    )
                    .disabled(!plan.resetEnabled)
                    .accessibilityIdentifier("quick_prefs_hud_reset")
                }

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(HudOverlayPaddingPreset.allCases, id: \.self) { preset in
                            let selected = plan.activePreset == preset
                            Button(hudPresetLabel(preset)) {
                                saveHudOverlayLayout(hudLayout.withPreset(preset))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .linkpointTouchTarget(
                                minWidth: CGFloat(plan.minimumTargetPoints),
                                minHeight: CGFloat(plan.minimumTargetPoints)
                            )
                            .tint(selected ? .accentColor : nil)
                            .themedButtonStateSemantics(.make(selected: selected, role: .radioButton))
                            .accessibilityIdentifier("quick_prefs_hud_preset_\(preset.rawValue)")
                        }
                    }
                }

                AccessibleLabeledSlider(
                    label: L10n.Shell.QuickPrefs.hudScale.localized(in: locale),
                    value: Binding(
                        get: { Float(hudLayout.globalScale) },
                        set: { raw in
                            var next = hudLayout
                            next.globalScale = HudOverlayLayoutSettings.snappedScale(Double(raw))
                            saveHudOverlayLayout(next)
                        }
                    ),
                    range: Float(plan.scaleRange.lowerBound) ... Float(plan.scaleRange.upperBound),
                    accessibilityIdentifier: "quick_prefs_hud_scale_slider",
                    formatValue: { QuickPrefsMath.percentLabel(Double($0), locale: locale) }
                )

                AccessibleLabeledSlider(
                    label: L10n.Shell.QuickPrefs.hudEdgePadding.localized(in: locale),
                    value: Binding(
                        get: { Float(hudLayout.horizontalPadding) },
                        set: { raw in
                            var next = hudLayout
                            next.horizontalPadding = HudOverlayLayoutSettings.snappedPadding(Double(raw))
                            saveHudOverlayLayout(next)
                        }
                    ),
                    range: Float(plan.paddingRange.lowerBound) ... Float(plan.paddingRange.upperBound),
                    accessibilityIdentifier: "quick_prefs_hud_horizontal_padding_slider",
                    formatValue: { QuickPrefsMath.percentLabel(Double($0), locale: locale) }
                )
                hudVisibilityControls
            }
        }

        // MARK: HUD Cluster Visibility (cycle 850)

        private var hudVisibilityControls: some View {
            let labels = HudClusterVisibilityLabels.localized(in: locale)
            return VStack(alignment: .leading, spacing: 4) {
                AccessibleSectionHeader(labels.sectionTitle)
                hudVisibilityToggle(
                    title: labels.topBarTitle,
                    summary: labels.topBarSummary,
                    isOn: hudVisibility.showTopEssentialsBar,
                    identifier: "quick_prefs_hud_visibility_top_bar"
                ) { value in
                    var next = hudVisibility
                    next.showTopEssentialsBar = value
                    saveHudClusterVisibility(next)
                }
                hudVisibilityToggle(
                    title: labels.movementPadTitle,
                    summary: labels.movementPadSummary,
                    isOn: hudVisibility.showMovementPad,
                    identifier: "quick_prefs_hud_visibility_movement_pad"
                ) { value in
                    var next = hudVisibility
                    next.showMovementPad = value
                    saveHudClusterVisibility(next)
                }
                hudVisibilityToggle(
                    title: labels.actionClusterTitle,
                    summary: labels.actionClusterSummary,
                    isOn: hudVisibility.showActionCluster,
                    identifier: "quick_prefs_hud_visibility_action_cluster"
                ) { value in
                    var next = hudVisibility
                    next.showActionCluster = value
                    saveHudClusterVisibility(next)
                }
                hudVisibilityToggle(
                    title: labels.bottomChatBarTitle,
                    summary: labels.bottomChatBarSummary,
                    isOn: hudVisibility.showBottomChatBar,
                    identifier: "quick_prefs_hud_visibility_bottom_chat_bar"
                ) { value in
                    var next = hudVisibility
                    next.showBottomChatBar = value
                    saveHudClusterVisibility(next)
                }
                hudVisibilityToggle(
                    title: labels.miniMapTitle,
                    summary: labels.miniMapSummary,
                    isOn: hudVisibility.showMiniMap,
                    identifier: "quick_prefs_hud_visibility_minimap"
                ) { value in
                    var next = hudVisibility
                    next.showMiniMap = value
                    saveHudClusterVisibility(next)
                }
                hudVisibilityToggle(
                    title: labels.performanceTitle,
                    summary: labels.performanceSummary,
                    isOn: hudVisibility.showPerformanceOverlays,
                    identifier: "quick_prefs_hud_visibility_performance"
                ) { value in
                    saveHudClusterVisibility(
                        hudVisibility
                            .withPerformanceOverlays(value)
                    )
                }
                Button(labels.showAll) {
                    saveHudClusterVisibility(
                        hudVisibility
                            .withAllPrimaryClustersShown()
                    )
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .linkpointTouchTarget(
                    minWidth: 44, minHeight: 44
                )
                .disabled(
                    hudVisibility.allPrimaryClustersVisible
                )
                .accessibilityIdentifier(
                    "quick_prefs_hud_visibility_show_all"
                )
            }
        }

        private func hudVisibilityToggle(
            title: String,
            summary: String,
            isOn: Bool,
            identifier: String,
            onChange: @escaping (Bool) -> Void
        ) -> some View {
            AccessibleSwitchRow(
                title: title,
                summary: summary,
                isOn: Binding(
                    get: { isOn },
                    set: { onChange($0) }
                )
            )
            .accessibilityIdentifier(identifier)
        }

        private func hudPresetLabel(_ preset: HudOverlayPaddingPreset) -> String {
            switch preset {
            case .none: return "None"
            case .compact: return "Compact"
            case .comfortable: return "Comfortable"
            case .safeInset: return "Safe Inset"
            }
        }

        // MARK: Sky & Lighting (spec §2.4, §3.6)

        private var skySection: some View {
            VStack(alignment: .leading, spacing: 8) {
                AccessibleSectionHeader(L10n.Shell.QuickPrefs.skyLighting.localized(in: locale))
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(QuickSkyPreset.allCases, id: \.self) { preset in
                            Button(preset.localizedLabel(in: locale)) {
                                renderingSettingsStore.applyQuickSkyPreset(preset)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .linkpointTouchTarget()
                            .tint(renderingSettingsStore.quickPrefsSkyPreset == preset ? .accentColor : nil)
                            .themedButtonStateSemantics(
                                .make(selected: renderingSettingsStore.quickPrefsSkyPreset == preset, role: .radioButton)
                            )
                            .accessibilityIdentifier(preset.testTag)
                        }
                    }
                }
            }
        }

        // MARK: Graphics & Performance (spec §2.5, §3.7)

        private var graphicsSection: some View {
            VStack(alignment: .leading, spacing: 8) {
                AccessibleSectionHeader(L10n.Settings.graphicsAndPerformance.localized(in: locale))
                AccessibleLabeledSlider(
                    label: L10n.Settings.drawDistance.localized(in: locale),
                    value: $drawDistanceDraft,
                    range: QuickPrefsMath.drawDistanceMin ... QuickPrefsMath.drawDistanceMax,
                    accessibilityIdentifier: "quick_prefs_draw_distance",
                    onEditingChanged: { editing in
                        if !editing {
                            // T5: the drawer range (64–256) is narrower
                            // than the persisted clamp (32–512); a stored
                            // 300 m reads back as 300 m while the thumb
                            // sits at its 256 max until moved.
                            renderingSettingsStore.setDrawDistance(Int(drawDistanceDraft.rounded()))
                        }
                    },
                    formatValue: { QuickPrefsMath.drawDistanceLabel($0, locale: locale) }
                )
                AccessibleLabeledSlider(
                    label: L10n.Shell.QuickPrefs.maxAvatarComplexity.localized(in: locale),
                    value: $complexityDraft,
                    range: Float(QuickPrefsMath.complexityMin) ... Float(QuickPrefsMath.complexityMax),
                    accessibilityIdentifier: "quick_prefs_max_complexity",
                    onEditingChanged: { editing in
                        if !editing {
                            // T17: writes multiples of 5,000 only.
                            let quantised = QuickPrefsMath.quantiseComplexity(complexityDraft)
                            complexityDraft = Float(quantised)
                            renderingSettingsStore.setQuickPrefsMaxAvatarComplexity(quantised)
                        }
                    },
                    formatValue: { QuickPrefsMath.complexityLabel(Int($0), locale: locale) }
                )
                AccessibleSwitchRow(
                    title: AlwaysShowFriendsLabels
                        .title(in: locale),
                    isOn: $alwaysShowFriends,
                    accessibilityIdentifier: "quick_prefs_always_show_friends"
                )
                .frame(minHeight: 48)
                Button {
                    showAvatarRenderExceptions = true
                } label: {
                    HStack(spacing: 8) {
                        Label(
                            L10n.Shell.QuickPrefs.avatarRenderExceptions.key,
                            systemImage: "person.crop.circle.badge.checkmark"
                        )
                        .linkpointFont(.subheadline)
                        Spacer()
                        let exceptionCount = renderingSettingsStore.avatarRenderExceptionSnapshot.count
                        if exceptionCount > 0 {
                            Text("\(exceptionCount)")
                                .linkpointFont(.caption)
                                .fontWeight(.semibold)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(.quaternary, in: Capsule())
                        }
                        Image(systemName: "chevron.forward")
                            .linkpointFont(.caption)
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("quick_prefs_avatar_render_exceptions")
                AccessibleSwitchRow(
                    title: L10n.Shell.QuickPrefs.glowBloom.localized(in: locale),
                    isOn: Binding(
                        get: { renderingSettingsStore.glowOn },
                        set: { renderingSettingsStore.setGlowOn($0) }
                    ),
                    accessibilityIdentifier: "quick_prefs_glow"
                )
                AccessibleSwitchRow(
                    title: L10n.Shell.QuickPrefs.batterySaver30Fps.localized(in: locale),
                    isOn: Binding(
                        get: { renderingSettingsStore.graphicsRenderPreferences.batterySaverEnabled },
                        set: { renderingSettingsStore.setQuickPrefsBatterySaver($0) }
                    ),
                    accessibilityIdentifier: "quick_prefs_battery_saver"
                )
                // T13: the effect (50%–72% scale + 30 FPS cap) is
                // host-side; this switch only flips the boolean.
            }
        }
    }

    // MARK: - Avatar Render Exceptions Manager Sheet

    struct AvatarRenderExceptionsSheetView: View {
        @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
        @Environment(\.dismiss) private var dismiss
        @Environment(\.locale) private var locale
        @Environment(\.linkpointTheme) private var theme
        @Environment(\.linkpointHighContrast) private var highContrast
        @Environment(\.linkpointColourblindPreset) private var colourblindPreset

        @AppStorage(AlwaysShowFriendsLabels.defaultsKey)
        private var alwaysShowFriends =
            AlwaysShowFriendsLabels.defaultEnabled
        @State private var searchQuery = ""
        @State private var filterMode: AvatarRenderExceptionFilter = .all
        @State private var showingClearAllConfirm = false

        private var filteredEntries: [AvatarRenderExceptionEntry] {
            AvatarRenderExceptionPolicy.filter(
                renderingSettingsStore.avatarRenderExceptionSnapshot,
                mode: filterMode,
                query: searchQuery
            )
        }

        var body: some View {
            List {
                Section {
                    AccessibleSwitchRow(
                        title: AlwaysShowFriendsLabels
                            .title(in: locale),
                        isOn: $alwaysShowFriends,
                        summary: AlwaysShowFriendsLabels
                            .summary(
                                maxArc: renderingSettingsStore
                                    .quickPrefsMaxAvatarComplexity,
                                in: locale
                            ),
                        accessibilityIdentifier: "avatar_render_always_show_friends_toggle"
                    )
                    .frame(minHeight: 48)
                }

                Section {
                    AccessibleLabeledTextField(
                        "Search",
                        text: $searchQuery,
                        prompt: "Search saved avatars or UUIDs",
                        accessibilityIdentifier: "avatar_render_exceptions_search_field",
                        bevelEnabled: true,
                        bevelIsRectangular: theme.layout.cornerSmall == 0,
                        bevelCornerSmallPt: theme.layout.cornerSmall
                    )
                    .autocorrectionDisabled()
                    #if canImport(UIKit)
                        .textInputAutocapitalization(.never)
                    #endif

                    Picker(
                        L10n.Shell.QuickPrefs.avatarRenderFilterMode.localized(in: locale),
                        selection: $filterMode
                    ) {
                        ForEach(AvatarRenderExceptionFilter.allCases, id: \.self) { mode in
                            Text(AvatarRenderOverrideLabels.filterLabel(mode, locale: locale)).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("avatar_render_exceptions_mode_picker")
                }

                Section {
                    if filteredEntries.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(
                                renderingSettingsStore.avatarRenderExceptionSnapshot.isEmpty
                                    ? "No saved avatar render exceptions."
                                    : "No exceptions match your current filter."
                            )
                            .linkpointFont(.subheadline)
                            .foregroundStyle(.secondary)
                            Text(L10n.Shell.QuickPrefs.avatarRenderEmptyHint.key)
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .padding(.vertical, 6)
                        .accessibilityIdentifier("avatar_render_exceptions_empty_state")
                    } else {
                        ForEach(filteredEntries) { entry in
                            HStack(alignment: .center, spacing: 12) {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(entry.name.isEmpty ? entry.id.uuidString : entry.name)
                                        .linkpointFont(.body)
                                        .fontWeight(.medium)
                                    Text(AvatarRenderOverrideLabels.settingLabel(entry.setting, locale: locale))
                                        .linkpointFont(.caption)
                                        .foregroundStyle(
                                            theme.statusColor(
                                                entry.setting == .alwaysRender ? .positive : .warning,
                                                colourblindPreset: colourblindPreset,
                                                highContrast: highContrast
                                            )
                                        )
                                }
                                Spacer(minLength: 8)
                                Button(L10n.Shell.QuickPrefs.avatarRenderNormally.key) {
                                    _ = renderingSettingsStore.removeAvatarRenderException(entry.id)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .frame(minHeight: 44)
                                .accessibilityIdentifier("avatar_render_exception_reset_\(entry.id.uuidString.lowercased())")
                            }
                            .padding(.vertical, 2)
                        }
                    }
                } header: {
                    Text(
                        L10n.Shell.QuickPrefs.avatarRenderSavedOverrides.formatted(
                            in: locale,
                            values: ["count": "\(filteredEntries.count)"]
                        )
                    )
                }

                if !renderingSettingsStore.avatarRenderExceptionSnapshot.isEmpty {
                    Section {
                        Button(role: .destructive) {
                            showingClearAllConfirm = true
                        } label: {
                            Label(L10n.Shell.QuickPrefs.avatarRenderClearAll.key, systemImage: "trash")
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }
                        .accessibilityIdentifier("avatar_render_exceptions_clear_all")
                    }
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .navigationTitle(L10n.Shell.QuickPrefs.avatarRenderExceptions.key)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(L10n.Shell.Common.done.key) {
                        dismiss()
                    }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("avatar_render_exceptions_done")
                }
            }
            .alert(L10n.Shell.QuickPrefs.avatarRenderClearAllTitle.key, isPresented: $showingClearAllConfirm) {
                Button(L10n.Shell.QuickPrefs.avatarRenderResetAllAction.key, role: .destructive) {
                    _ = renderingSettingsStore.clearAvatarRenderExceptions()
                }
                Button(L10n.Common.cancel.key, role: .cancel) {}
            } message: {
                Text(L10n.Shell.QuickPrefs.avatarRenderClearAllMessage.key)
            }
            .linkpointSheetChrome(
                title: L10n.Shell.QuickPrefs.avatarRenderExceptions,
                showsDismissButton: false
            )
            .accessibilityIdentifier("avatar_render_exceptions_sheet")
            #if canImport(UIKit)
                .navigationBarTitleDisplayMode(.inline)
            #endif
        }
    }
#endif

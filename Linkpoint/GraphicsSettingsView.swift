// Linkpoint for iOS — Graphics & Quality settings (mirror cycle 116).
//
// The SL-style Preferences → Graphics panel from trunk commit
// `6bb511b5` (`GraphicsSettingsSection.kt`), translated to iOS
// parameters — a SwiftUI Form sheet, not a Compose panel:
//
// - There is no unified Settings screen in the iOS shell yet, so
//   this section lives as its own sheet from the connected view —
//   the same pattern as the LOD, Camera, and Text Mode sheets. A
//   unified Settings screen is the follow-up that hosts this
//   section under its Graphics heading.
// - Touch input, single-window phone/tablet form factor, safe
//   areas: sliders are full-width with large tap targets and
//   Dynamic Type text; the sheet dismisses by swipe-down, which
//   discards nothing — every change is saved immediately, so there
//   is no draft to lose.
// - The trunk panel's four tabs (General / Mesh & Avatars /
//   Lighting & Shadows / Hardware & XR) become Form sections —
//   iOS-idiomatic, no tab bar to translate. The Hardware & XR tab
//   (VRAM budget, stereo preview, IPD, head tracking) is NOT
//   mirrored: those trunk prefs are a later cycle's scope, and
//   the VRAM/ARC/shadow-scale/sky/GPU-skinning fields have no iOS
//   store yet (O116.2) — they ride the snapshot as trunk codec
//   defaults, never as invented iOS controls.
// - The trunk's live V-Sync preview (display Hz + power state)
//   reads the real iOS snapshot (`DevicePowerState.current` +
//   active `UIWindowScene.screen.maximumFramesPerSecond`) — no invented battery API.
// - Haptics: the toggle commits `hapticFeedbackEnabled` live and
//   gates all app `.sensoryFeedback` triggers via `@Environment(\.hapticsEnabled)`.
// - Every slider commits on edit end (the `LodSettingsView`
//   pattern); toggles, pickers, and preset actions commit at once.
//   Values are clamped by `GraphicsRenderPreferences.clamped()`
//   on every save, never trusted as-is.
//
// HONEST LINES (carried from the spec, not softened):
// - Preset matching uses the bridge shadow detail (iOS default 2);
//   the trunk preset default is 1, so a fresh Mid preset can read
//   "Custom (~Mid)" until the shadow-detail default is reconciled
//   (O116.3).
// - Battery Saver manages dynamic resolution while it is on: the
//   toggle shows on and is disabled, exactly like the trunk panel
//   (F116.4) — the 50%–72% scale + 30 FPS cap override the
//   dynamic-resolution switch.
// - The Metal renderer does not exist yet: these settings persist
//   and this UI edits them; the renderer leg applies them (O116.5).
//   The V-Sync badge is a resolved pacing decision, not a claim
//   about Metal vsync semantics.

import SwiftUI

/// Settings → Graphics & Quality section. Edits the bridge's
/// graphics render preferences live: every change is clamped,
/// persisted under the logged-in account, and (once the renderer
/// leg lands) applied to the renderer — no relog, no rebuild.
struct GraphicsSettingsView: View {
    var embeddedInNavigationStack: Bool = false
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore
    @Environment(NetworkDataSaverMonitor.self) private var dataSaverMonitor
    @Environment(\.locale) private var locale
    @Environment(\.linkpointTheme) private var theme
    @Environment(\.linkpointHighContrast) private var highContrast
    @Environment(\.linkpointColourblindPreset) private var colourblindPreset
    @State private var prefs: GraphicsRenderPreferences = .default
    @State private var showSavePresetDialog = false
    @State private var newPresetName = ""
    @State private var showLodDebugDisclosure = false
    @State private var showBeaconsDisclosure = false
    @State private var showMotionSmoothingDisclosure = false
    // Slider drafts (the `LodSettingsView` pattern): the slider binds
    // to the draft so the thumb tracks the drag, and the draft
    // commits into `prefs` when the drag ends.
    @State private var qualityLevelDraft: Float = Float(GraphicsPreset.recommended.rawValue)
    @State private var drawDistanceDraft: Float = GraphicsRenderPreferences.default.drawDistanceMeters
    @State private var maxObjectsDraft: Float = Float(GraphicsRenderPreferences.default.maxDrawnObjects)
    @State private var lodFactorDraft: Float = GraphicsRenderPreferences.default.lodFactor
    // Aurora atmosphere drafts (mirror cycle 181, Android c6c98df0
    // `GraphicsSettingsSection.kt` LIGHTING tab): same commit-on-
    // edit-end pattern as the other sliders.
    @State private var godRaysIntensityDraft: Float = GraphicsRenderPreferences.default.auroraGodRaysIntensity
    @State private var skyAuroraIntensityDraft: Float = GraphicsRenderPreferences.default.auroraSkyIntensity
    @State private var fogDensityDraft: Float = GraphicsRenderPreferences.default.auroraFogDensityMultiplier
    @State private var bloomStrengthDraft: Float = GraphicsRenderPreferences.default.auroraBloomStrength
    @State private var nameTagSettings: WorldBillboardLabelSettings = .defaultSettings
    @State private var nameTagMaxDistanceDraft: Float = WorldBillboardLabelSettings.defaultMaxDistanceMeters

    private var snapshot: GraphicsQualitySnapshot {
        prefs.snapshot(shadowDetail: renderingSettingsStore.shadowDetail, glowOn: renderingSettingsStore.glowOn)
    }

    private var exactPreset: GraphicsPreset? {
        WorldRenderOptimization.matchingPreset(snapshot)
    }

    private var sliderLevel: Int {
        WorldRenderOptimization.nearestPresetLevel(snapshot)
    }

    private var activeSavedPreset: SavedGraphicsPreset? {
        prefs.savedPresets.first { $0.snapshot.approxEquals(snapshot) }
    }

    private var statusLabel: String {
        if let active = activeSavedPreset {
            return "Preset: \(active.name)"
        }
        if let exact = exactPreset {
            return exact.label
        }
        return "Custom (~\(GraphicsPreset.byLevel(sliderLevel).label))"
    }

    @MainActor
    private var liveVSyncDecision: VSyncDecision {
        let power = DevicePowerState.current(appBatterySaver: prefs.batterySaverEnabled)
        return AdaptiveVSyncController().resolve(
            mode: prefs.vsyncMode,
            displayRefreshHz: DevicePowerState.currentDisplayRefreshHz(),
            power: power
        )
    }

    @MainActor
    private var livePowerLabel: String {
        let power = DevicePowerState.current(appBatterySaver: prefs.batterySaverEnabled)
        var label = "\(Int(DevicePowerState.currentDisplayRefreshHz().rounded())) Hz display"
        label += " · "
        label += power.isCharging ? "Charging" : "\(power.batteryPercent)% battery"
        if power.osPowerSaveMode { label += " · OS Power Saver" }
        if power.thermalThrottling { label += " · Thermal limit" }
        return label
    }

    private func commit(_ next: GraphicsRenderPreferences) {
        prefs = next.clamped()
        // Keep the slider drafts in step with the committed values
        // (tier chips, saved presets, and Reset change the values
        // without a drag).
        drawDistanceDraft = prefs.drawDistanceMeters
        maxObjectsDraft = Float(prefs.maxDrawnObjects)
        lodFactorDraft = prefs.lodFactor
        godRaysIntensityDraft = prefs.auroraGodRaysIntensity
        skyAuroraIntensityDraft = prefs.auroraSkyIntensity
        fogDensityDraft = prefs.auroraFogDensityMultiplier
        bloomStrengthDraft = prefs.auroraBloomStrength
        qualityLevelDraft = Float(WorldRenderOptimization.nearestPresetLevel(snapshot))
        renderingSettingsStore.updateGraphicsRenderPreferences(prefs)
    }

    private func commitNameTags(_ next: WorldBillboardLabelSettings) {
        let clamped = next.clamped()
        nameTagSettings = clamped
        nameTagMaxDistanceDraft = clamped.maxDistanceMeters
        renderingSettingsStore.updateNameTagSettings(clamped)
    }

    private func nameTagModeTitle(_ mode: NameTagDisplayMode) -> L10nKey {
        switch mode {
        case .off:
            return L10n.Shell.Graphics.nameTagsModeOff
        case .othersOnly:
            return L10n.Shell.Graphics.nameTagsModeOthers
        case .all:
            return L10n.Shell.Graphics.nameTagsModeAll
        }
    }

    private func friendColorTitle(_ color: FriendNameTagColor) -> L10nKey {
        switch color {
        case .gold:
            return L10n.Shell.Graphics.nameTagsFriendColorGold
        case .green:
            return L10n.Shell.Graphics.nameTagsFriendColorGreen
        case .cyan:
            return L10n.Shell.Graphics.nameTagsFriendColorCyan
        case .lavender:
            return L10n.Shell.Graphics.nameTagsFriendColorLavender
        }
    }

    var body: some View {
        Form {
            Section {
                Text(L10n.Shell.Graphics.switchBetweenFullMetalFilament.key)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                Picker(L10n.Shell.Graphics.v3dRenderEngine2.key, selection: Binding(
                    get: { RenderBackend.byKey(prefs.renderBackendKey) },
                    set: { next in
                        var updated = prefs
                        updated.renderBackendKey = next.key
                        prefs = updated.clamped()
                        renderingSettingsStore.setRenderBackend(next)
                    }
                )) {
                    ForEach(RenderBackend.allCases, id: \.self) { backend in
                        Text(backend.label)
                            .linkpointFont(.body)
                            .tag(backend)
                            .accessibilityIdentifier("settings_render_engine_\(backend.key)")
                    }
                }
                .pickerStyle(.inline)
                .accessibilityLabel(L10n.Shell.Graphics.v3dRenderEngine2.key)
                Text(renderingSettingsStore.renderBackendStatus.statusLine)
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("settings_render_engine_status")
                    .linkpointPoliteStatus(renderingSettingsStore.renderBackendStatus.statusLine)
                if renderingSettingsStore.renderBackendStatus.fallbackOccurred,
                   let reason = renderingSettingsStore.renderBackendStatus.fallbackReason {
                    Text(reason)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text(L10n.Shell.Graphics.v3dRenderEngine.key)
                    .accessibilityAddTraits(.isHeader)
            } footer: {
                // Persisted now; Metal renderer leg applies it (O116.5).
                Text(LocalizedStringKey("settings.graphics.engine.footer"))
                    .linkpointFont(.footnote)
            }

            Section {
                AccessibleSwitchRow(
                    title: L10n.Shell.Ui.batterySaver.localized(in: locale),
                    isOn: Binding(
                        get: { prefs.batterySaverEnabled },
                        set: { next in
                            var updated = prefs
                            updated.batterySaverEnabled = next
                            commit(updated)
                        }
                    ),
                    summary: prefs.batterySaverEnabled
                        ? "Active — 3D resolution reduced (50%–72% scale) and framerate capped at 30 FPS to extend battery life."
                        : "Off — reduces 3D render resolution and caps framerate to 30 FPS for power efficiency.",
                    accessibilityIdentifier: "settings_battery_saver_toggle"
                )
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.Shell.Graphics.vSyncFramePacing.key)
                        .linkpointFont(.headline)
                        .linkpointHeading(.h3)
                    Picker(L10n.Shell.Graphics.vSyncMode.key, selection: Binding(
                        get: { prefs.vsyncMode },
                        set: { next in
                            var updated = prefs
                            updated.vsyncModeKey = next.key
                            commit(updated)
                        }
                    )) {
                        ForEach(VSyncMode.allCases, id: \.self) { mode in
                            Text(mode.shortLabel)
                                .tag(mode)
                                .accessibilityIdentifier("settings_vsync_\(mode.key)")
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel(L10n.Shell.Graphics.vSyncMode.key)
                    Text(AppLocalization.string("graphics.vsync.live_target", locale: locale, placeholders: ["summary": prefs.vsyncMode.summary, "badge": liveVSyncDecision.statusBadge, "power": livePowerLabel]))
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("settings_vsync_live_summary")
                        .linkpointPoliteStatus("\(prefs.vsyncMode.summary). Live target: \(liveVSyncDecision.statusBadge)")
                }
                appleThermalPowerBadgeRow
            } header: {
                Text(L10n.Shell.Graphics.powerEfficiencyAdaptiveVSync.key)
                    .accessibilityAddTraits(.isHeader)
            } footer: {
                Text(L10n.Shell.Graphics.batterySaverCapsTheFrame.key)
                    .linkpointFont(.footnote)
            }

            Section {
                AccessibleLabeledSlider(
                    label: L10n.Shell.Graphics.performanceVsQuality.localized(in: locale),
                    value: $qualityLevelDraft,
                    range: 0 ... Float(GraphicsPreset.allCases.count - 1),
                    step: 1,
                    summary: exactPreset?.summary ?? "Custom settings — move slider or pick a tier to apply a standard Second Life quality profile.",
                    accessibilityLabelOverride: "Graphics quality",
                    accessibilityIdentifier: "settings_graphics_quality_slider",
                    onEditingChanged: { editing in
                        if !editing {
                            let picked = GraphicsPreset.byLevel(Int(qualityLevelDraft.rounded()))
                            commit(prefs.applyingPreset(picked))
                            // A hand-picked preset re-pins the
                            // adaptive-quality ceiling (mirror
                            // cycle 142).
                            renderingSettingsStore.noteUserPreset(picked)
                            qualityLevelDraft = Float(sliderLevel)
                        }
                    },
                    formatValue: { level in
                        exactPreset?.label ?? "Custom (\(GraphicsPreset.byLevel(Int(level.rounded())).label))"
                    }
                )
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(GraphicsPreset.allCases, id: \.self) { preset in
                            Button(preset.shortLabel) {
                                commit(prefs.applyingPreset(preset))
                                // A hand-picked preset re-pins the
                                // adaptive-quality ceiling (mirror
                                // cycle 142 — the PC's
                                // `applyGraphicsPresetFromUi`).
                                renderingSettingsStore.noteUserPreset(preset)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .linkpointTouchTarget()
                            .tint(exactPreset == preset ? .accentColor : nil)
                            .accessibilityAddTraits(exactPreset == preset ? .isSelected : [])
                            .accessibilityIdentifier("settings_graphics_preset_\(preset.key)")
                        }
                    }
                }
            } header: {
                Text(L10n.Shell.Graphics.qualityAndSpeedLowTo.key)
                    .accessibilityAddTraits(.isHeader)
            } footer: {
                Text(AppLocalization.string("graphics.summary_line", locale: locale, placeholders: ["status": statusLabel, "distance": "\(Int(prefs.drawDistanceMeters))", "objects": "\(prefs.maxDrawnObjects)", "lod": String(format: "%.2fx", prefs.lodFactor), "battery": prefs.batterySaverEnabled ? AppLocalization.string("graphics.battery_saver_suffix", locale: locale) : ""]))
                    .linkpointFont(.footnote)
            }

            Section {
                AccessibleSwitchRow(
                    title: L10n.Shell.Graphics.adaptiveQuality.localized(in: locale),
                    isOn: Binding(
                        get: { prefs.adaptiveQualityEnabled },
                        set: { next in
                            var updated = prefs
                            updated.adaptiveQualityEnabled = next
                            commit(updated)
                        }
                    ),
                    accessibilityIdentifier: "settings_adaptive_quality_toggle"
                )
                Text(prefs.adaptiveQualityEnabled
                    ? "\(renderingSettingsStore.adaptiveQualityStatus). \(L10n.Shell.Graphics.adaptiveEnabledDetail.localized(in: locale))"
                    : L10n.Shell.Graphics.adaptiveDisabledDetail.localized(in: locale))
                    .linkpointFont(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("settings_adaptive_quality_summary")
                    .linkpointPoliteStatus(prefs.adaptiveQualityEnabled ? renderingSettingsStore.adaptiveQualityStatus : nil)
            } header: {
                Text(L10n.Shell.Graphics.adaptiveQualityDeltafps.key)
                    .accessibilityAddTraits(.isHeader)
            } footer: {
                // Mirroring linkpoint-pc be19cf5b slice 5 (6 low samples to drop,
                // 20 high samples to restore, 10-sample cooldown).
                Text(LocalizedStringKey("settings.graphics.adaptive.footer"))
                    .linkpointFont(.footnote)
            }

            Section {
                HStack {
                    Text(AppLocalization.string("graphics.presets.saved_count", locale: locale, placeholders: ["count": "\(prefs.savedPresets.count)", "max": "\(SavedGraphicsPresetCodec.maxSavedPresets)"]))
                        .linkpointFont(.body)
                    Spacer()
                    Button(L10n.Common.save.key) {
                        newPresetName = activeSavedPreset?.name ?? ""
                        showSavePresetDialog = true
                    }
                    .accessibilityIdentifier("settings_graphics_save_preset")
                }
                if prefs.savedPresets.isEmpty {
                    Text(L10n.Shell.Graphics.saveCustomGraphicsProfilesE.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(prefs.savedPresets, id: \.name) { preset in
                        HStack {
                            Button(preset.name) {
                                commit(prefs.applyingSnapshot(preset.snapshot))
                            }
                            .accessibilityIdentifier("settings_saved_preset_\(preset.name.lowercased().replacingOccurrences(of: " ", with: "_"))")
                            Spacer()
                            if activeSavedPreset?.name.lowercased() == preset.name.lowercased() {
                                Text(L10n.Shell.Common.active.key)
                                    .linkpointFont(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            Button(role: .destructive) {
                                var updated = prefs
                                updated.savedPresets.removeAll { $0.name.lowercased() == preset.name.lowercased() }
                                commit(updated)
                            } label: {
                                Image(systemName: "trash")
                            }
                            .accessibilityLabel(L10n.Shell.Ui.deleteSavedPreset.formatted(in: locale, ["v1": "\(preset.name)"]))
                            .accessibilityIdentifier("settings_delete_preset_\(preset.name.lowercased().replacingOccurrences(of: " ", with: "_"))")
                        }
                    }
                }
            } header: {
                Text(L10n.Shell.Graphics.savedGraphicsPresets.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                AccessibleLabeledSlider(
                    label: L10n.Settings.drawDistance.localized(in: locale),
                    value: $drawDistanceDraft,
                    range: WorldRenderOptimization.minDrawDistanceMeters ... WorldRenderOptimization.maxDrawDistanceMeters,
                    step: 1,
                    summary: "Visibility horizon for prims, meshes, and residents (32m–512m, SL standard, default 128m). Distance culling only — draw distance hides distant objects, while LOD factor reduces detail.",
                    accessibilityLabelOverride: "Draw distance",
                    accessibilityIdentifier: "settings_draw_distance_slider",
                    onEditingChanged: { editing in
                        if !editing {
                            var updated = prefs
                            updated.drawDistanceMeters = WorldRenderOptimization.clampDrawDistance(drawDistanceDraft)
                            commit(updated)
                        }
                    },
                    formatValue: { AccessibleControlsDefaults.formatWholeMeters(Double($0)) }
                )
                AccessibleLabeledSlider(
                    label: L10n.Shell.Graphics.maxRenderedObjects.localized(in: locale),
                    value: $maxObjectsDraft,
                    range: Float(WorldRenderOptimization.minDrawnObjects) ... Float(WorldRenderOptimization.maxDrawnObjects),
                    step: 10,
                    unit: .integer,
                    summary: L10n.Shell.Graphics.capsSimultaneousVisibleObjectsClosest.localized(in: locale),
                    accessibilityLabelOverride: "Max rendered objects",
                    accessibilityIdentifier: "settings_max_objects_slider",
                    onEditingChanged: { editing in
                        if !editing {
                            var updated = prefs
                            updated.maxDrawnObjects = WorldRenderOptimization.clampMaxObjects(Int(maxObjectsDraft.rounded()))
                            commit(updated)
                        }
                    }
                )
                AccessibleSwitchRow(
                    title: L10n.Shell.Graphics.dynamicResolutionScaling.localized(in: locale),
                    isOn: Binding(
                        get: { prefs.dynamicResolutionEnabled || prefs.batterySaverEnabled },
                        set: { next in
                            var updated = prefs
                            updated.dynamicResolutionEnabled = next
                            commit(updated)
                        }
                    ),
                    summary: prefs.batterySaverEnabled
                        ? "Managed by Battery Saver — 3D render scale capped at 50%–72% and 30 FPS."
                        : prefs.dynamicResolutionEnabled
                        ? "Automatically adjusts GPU render scale under heavy scenes to hold smooth FPS."
                        : "Off — always renders at native viewport resolution.",
                    enabled: !prefs.batterySaverEnabled,
                    accessibilityIdentifier: "settings_dynamic_res_toggle"
                )
                AccessibleSwitchRow(
                    title: L10n.Shell.Graphics.predictiveTexturePreloading.localized(in: locale),
                    isOn: Binding(
                        get: { prefs.predictiveTexturePreloading },
                        set: { next in
                            var updated = prefs
                            updated.predictiveTexturePreloading = next
                            commit(updated)
                        }
                    ),
                    summary: prefs.predictiveTexturePreloading
                        ? "Active — preloads low-res mipmaps (32–128px) in the expanded frustum before objects enter view."
                        : "Off — textures load only after objects enter the active viewport.",
                    accessibilityIdentifier: "settings_predictive_preload_toggle"
                )
                if prefs.predictiveTexturePreloading,
                   renderingSettingsStore.dataSaverCaps.suspendPredictivePreloading {
                    Text(
                        L10n.Shell.Ui.pausedByDataSaverNote.formatted(
                            in: locale,
                            ["v1": renderingSettingsStore.dataSaverCaps.triggerReason.shortTriggerLabel]
                        )
                    )
                    .linkpointFont(.footnote)
                    .foregroundStyle(theme.statusColor(.warning, colourblindPreset: colourblindPreset, highContrast: highContrast))
                    .accessibilityIdentifier("settings_predictive_preload_data_saver_note")
                }
            } header: {
                Text(L10n.Shell.Graphics.general.key)
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                // Matches RenderVolumeLODFactor (0.5x–4.0x, default 1.25x, cap 4.0);
                // reconciled with LodPreferences in GraphicsSettingsView (O116.1).
                AccessibleLabeledSlider(
                    label: L10n.Shell.Graphics.objectMeshDetailLodFactor.localized(in: locale),
                    value: $lodFactorDraft,
                    range: WorldRenderOptimization.minLodFactor ... WorldRenderOptimization.maxLodFactor,
                    step: 0.05,
                    unit: .multiplier,
                    summary: LocalizedStrings.resolve(L10nKey(rawValue: "settings.graphics.lod.description"), locale: locale),
                    accessibilityLabelOverride: "Object and mesh detail L O D factor",
                    accessibilityIdentifier: "settings_lod_factor_slider",
                    onEditingChanged: { editing in
                        if !editing {
                            var updated = prefs
                            updated.lodFactor = WorldRenderOptimization.clampLodFactor(lodFactorDraft)
                            commit(updated)
                        }
                    }
                )
                AccessibleLabeledSlider(
                    label: L10n.Shell.Lod.avatarLodFactor.localized(in: locale),
                    value: .constant(LodPreferences.defaultAvatarLodFactor),
                    range: 0.01 ... 4.0,
                    summary: "Avatar LOD is not modelled yet — no avatar LOD resolver exists (design §6).",
                    enabled: false,
                    accessibilityLabelOverride: "Avatar L O D factor, disabled",
                    formatValue: { LodDebugFormat.lodFactorText($0) }
                )
                AccessibleSwitchRow(
                    title: L10n.Shell.Graphics.hapticFeedback.localized(in: locale),
                    isOn: Binding(
                        get: { prefs.hapticFeedbackEnabled },
                        set: { next in
                            var updated = prefs
                            updated.hapticFeedbackEnabled = next
                            commit(updated)
                        }
                    ),
                    summary: "Controls tactile haptic feedback across Linkpoint controls, HUD chips, appearance pickers, and the virtual movement joystick.",
                    accessibilityLabelOverride: "Haptic feedback",
                    accessibilityIdentifier: "settings_haptic_feedback_toggle"
                )
                AccessibleSwitchRow(
                    title: L10n.Shell.Graphics.progressiveAvatarLoadIn.localized(in: locale),
                    isOn: Binding(
                        get: { prefs.auroraProgressiveAvatarStreaming },
                        set: { next in
                            var updated = prefs
                            updated.auroraProgressiveAvatarStreaming = next
                            commit(updated)
                        }
                    ),
                    summary: L10n.Shell.Graphics.streamsYourAvatarNearbyResidents.localized(in: locale),
                    accessibilityIdentifier: "settings_progressive_avatar_toggle"
                )
            } header: {
                Text(L10n.Shell.Graphics.meshAvatars.key)
                    .accessibilityAddTraits(.isHeader)
            } footer: {
                // VRAM budget, avatar complexity, shadow scale, and dynamic sky
                // arrive with the renderer leg — not re-created here (O116.2).
                Text(LocalizedStringKey("settings.graphics.mesh_avatars.footer"))
                    .linkpointFont(.footnote)
            }

            Section {
                ShadowDetailPicker()
                SpotShadowMapsStatusView()
                Picker(L10n.Shell.Ui.ambientOcclusionSsao.key, selection: Binding(
                    get: { prefs.ssaoQuality },
                    set: { next in
                        var updated = prefs
                        updated.ssaoQualityKey = next.key
                        commit(updated)
                    }
                )) {
                    ForEach(SsaoQuality.allCases, id: \.self) { quality in
                        Text(quality.label)
                            .linkpointFont(.body)
                            .tag(quality)
                    }
                }
                .accessibilityIdentifier("settings_ssao_quality_picker")

                Picker(L10n.Shell.Ui.antiAliasing.key, selection: Binding(
                    get: { prefs.antiAliasingMode },
                    set: { next in
                        var updated = prefs
                        updated.antiAliasingModeKey = next.key
                        commit(updated)
                    }
                )) {
                    ForEach(AntiAliasingMode.allCases, id: \.self) { mode in
                        Text(mode.label)
                            .linkpointFont(.body)
                            .tag(mode)
                    }
                }
                .accessibilityIdentifier("settings_anti_aliasing_picker")

                AccessibleSwitchRow(
                    title: L10n.Shell.Ui.screenSpaceReflectionsSsr.localized(in: locale),
                    isOn: Binding(
                        get: { prefs.resolvedSsrEnabled },
                        set: { next in
                            var updated = prefs
                            updated.ssrEnabled = next
                            commit(updated)
                        }
                    ),
                    summary: "Adds screen-space reflections on glossy and wet surfaces on the Metal Filament renderer.",
                    accessibilityIdentifier: "settings_ssr_toggle"
                )
            } header: {
                Text(LocalizedStringKey("settings.graphics.lighting_shadows"))
                    .accessibilityAddTraits(.isHeader)
            } footer: {
                if let options = renderingSettingsStore.sunShadowOptions {
                    Text(AppLocalization.string("graphics.render_shadow_detail_note", locale: locale, placeholders: ["state": AppLocalization.string(renderingSettingsStore.sunShadowsActive ? "shell.common.on_title" : "shell.common.off_title", locale: locale), "size": "\(options.mapSize)", "fractions": options.splitFractions.map { String(format: "%.3f", $0) }.joined(separator: ", ")]))
                        .linkpointFont(.footnote)
                } else {
                    Text(LocalizedStringKey("settings.graphics.shadow_detail_footer"))
                        .linkpointFont(.footnote)
                }
            }

            Section {
                AccessibleSwitchRow(
                    title: L10n.Shell.Graphics.sunMoonGodRays.localized(in: locale),
                    isOn: Binding(
                        get: { prefs.auroraGodRaysEnabled },
                        set: { next in
                            var updated = prefs
                            updated.auroraGodRaysEnabled = next
                            commit(updated)
                        }
                    ),
                    summary: L10n.Shell.Graphics.crepuscularRadialLightShaftsAround.localized(in: locale),
                    accessibilityIdentifier: "settings_god_rays_toggle"
                )
                if prefs.auroraGodRaysEnabled {
                    AccessibleLabeledSlider(
                        label: L10n.Shell.Graphics.godRayIntensity.localized(in: locale),
                        value: $godRaysIntensityDraft,
                        range: 0 ... 1,
                        step: 0.01,
                        unit: .percent,
                        accessibilityLabelOverride: "God-ray intensity",
                        accessibilityIdentifier: "settings_god_rays_intensity",
                        onEditingChanged: { editing in
                            if !editing {
                                var updated = prefs
                                updated.auroraGodRaysIntensity = godRaysIntensityDraft
                                commit(updated)
                            }
                        }
                    )
                }
                AccessibleSwitchRow(
                    title: L10n.Shell.Graphics.nightTwilightSkyAurora.localized(in: locale),
                    isOn: Binding(
                        get: { prefs.auroraSkyEnabled },
                        set: { next in
                            var updated = prefs
                            updated.auroraSkyEnabled = next
                            commit(updated)
                        }
                    ),
                    summary: L10n.Shell.Graphics.animatedNorthernLightsCurtainsAcross.localized(in: locale),
                    accessibilityIdentifier: "settings_sky_aurora_toggle"
                )
                if prefs.auroraSkyEnabled {
                    AccessibleLabeledSlider(
                        label: L10n.Shell.Graphics.skyAuroraIntensity.localized(in: locale),
                        value: $skyAuroraIntensityDraft,
                        range: 0 ... 1,
                        step: 0.01,
                        unit: .percent,
                        accessibilityLabelOverride: "Sky aurora intensity",
                        accessibilityIdentifier: "settings_sky_aurora_intensity",
                        onEditingChanged: { editing in
                            if !editing {
                                var updated = prefs
                                updated.auroraSkyIntensity = skyAuroraIntensityDraft
                                commit(updated)
                            }
                        }
                    )
                }
                AccessibleLabeledSlider(
                    label: L10n.Shell.Graphics.atmosphericFogDensity.localized(in: locale),
                    value: $fogDensityDraft,
                    range: 0 ... 2,
                    step: 0.01,
                    unit: .multiplier,
                    summary: L10n.Shell.Graphics.scalesHeightAwareAtmosphericHaze.localized(in: locale),
                    accessibilityLabelOverride: "Atmospheric fog density",
                    accessibilityIdentifier: "settings_fog_density_slider",
                    onEditingChanged: { editing in
                        if !editing {
                            var updated = prefs
                            updated.auroraFogDensityMultiplier = fogDensityDraft
                            commit(updated)
                        }
                    }
                )
                VStack(alignment: .leading, spacing: 4) {
                    AccessibleSwitchRow(
                        title: L10n.Shell.QuickPrefs.glowBloom.localized(in: locale),
                        isOn: Binding(
                            get: { renderingSettingsStore.glowOn },
                            set: { renderingSettingsStore.setGlowOn($0) }
                        ),
                        summary: renderingSettingsStore.glowOn
                            ? "Glowing faces bloom — bright faces soften into the scene"
                            : "Off — no bloom post-processing",
                        accessibilityIdentifier: "settings_glow_toggle"
                    )
                    Text(L10n.Shell.Glow.bloomFiresOnAnyPixel.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
                AccessibleLabeledSlider(
                    label: L10n.Shell.Graphics.bloomGlowStrength.localized(in: locale),
                    value: $bloomStrengthDraft,
                    range: 0 ... 1.5,
                    step: 0.01,
                    unit: .multiplier,
                    summary: renderingSettingsStore.glowOn
                        ? "Adjusts bloom intensity in Filament on Metal."
                        : "Enable Glow / Bloom above to apply bloom strength.",
                    enabled: renderingSettingsStore.glowOn,
                    accessibilityLabelOverride: "Bloom glow strength",
                    accessibilityIdentifier: "settings_bloom_strength_slider",
                    onEditingChanged: { editing in
                        if !editing {
                            var updated = prefs
                            updated.auroraBloomStrength = bloomStrengthDraft
                            commit(updated)
                        }
                    }
                )
            } header: {
                Text(L10n.Shell.Graphics.auroraAtmosphereShaders.key)
                    .accessibilityAddTraits(.isHeader)
            } footer: {
                // Mirror cycle 181 (Android c6c98df0); settings persist until the
                // Metal renderer leg applies them (O116.5). Force Sky Aurora Preview
                // rides the PhotoTools drawer iOS landing (O181-2).
                Text(LocalizedStringKey("settings.graphics.aurora.footer"))
                    .linkpointFont(.footnote)
            }

            Section {
                AccessibleSwitchRow(
                    title: L10n.Shell.Beacons.highlightTransparent.localized(in: locale),
                    isOn: Binding(
                        get: { renderingSettingsStore.highlightTransparentEnabled },
                        set: { renderingSettingsStore.setHighlightTransparentEnabled($0) }
                    ),
                    summary: L10n.Shell.Beacons.highlightTransparentSummary.localized(in: locale),
                    accessibilityIdentifier: "settings_highlight_transparent_toggle"
                )

                DisclosureGroup(L10n.Shell.Beacons.title.key, isExpanded: $showBeaconsDisclosure) {
                    Text(L10n.Shell.Beacons.beaconsSummary.key)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                    ForEach(BeaconCategory.allCases, id: \.self) { category in
                        AccessibleSwitchRow(
                            title: beaconCategoryLabel(for: category),
                            isOn: Binding(
                                get: { renderingSettingsStore.beaconSettings.isEnabled(category) },
                                set: { renderingSettingsStore.setBeaconCategory(category, enabled: $0) }
                            ),
                            accessibilityIdentifier: "settings_beacon_\(category.rawValue)_toggle"
                        )
                    }
                    AccessibleSwitchRow(
                        title: L10n.Shell.Beacons.showBeaconLines.localized(in: locale),
                        isOn: Binding(
                            get: { renderingSettingsStore.beaconSettings.showBeaconLines },
                            set: { renderingSettingsStore.setBeaconShowLines($0) }
                        ),
                        accessibilityIdentifier: "settings_beacon_lines_toggle"
                    )
                    AccessibleSwitchRow(
                        title: L10n.Shell.Beacons.showHighlights.localized(in: locale),
                        isOn: Binding(
                            get: { renderingSettingsStore.beaconSettings.showHighlights },
                            set: { renderingSettingsStore.setBeaconShowHighlights($0) }
                        ),
                        accessibilityIdentifier: "settings_beacon_highlights_toggle"
                    )
                    AccessibleLabeledSlider(
                        label: L10n.Shell.Beacons.beamWidth.localized(in: locale),
                        value: Binding<Double>(
                            get: { Double(renderingSettingsStore.beaconSettings.lineWidth) },
                            set: { renderingSettingsStore.setBeaconLineWidth(Int($0.rounded())) }
                        ),
                        range: Double(BeaconOverlaySettings.minLineWidth) ... Double(BeaconOverlaySettings.maxLineWidth),
                        step: 1,
                        unit: .integer,
                        accessibilityIdentifier: "settings_beacon_width_slider"
                    )
                    if renderingSettingsStore.hasActiveBeacon {
                        Button(role: .destructive) {
                            renderingSettingsStore.clearAllBeacons()
                        } label: {
                            Text(L10n.Shell.Beacons.clearAllBeacons.key)
                                .linkpointFont(.callout, weight: .semibold)
                        }
                        .accessibilityIdentifier("settings_beacon_clear_all_button")
                    }
                }
                .accessibilityIdentifier("settings_beacons_disclosure")
                DisclosureGroup(L10n.Shell.Ui.lodDebugOverlay.key, isExpanded: $showLodDebugDisclosure) {
                    AccessibleSwitchRow(
                        title: L10n.Shell.Lod.showLodDebug.localized(in: locale),
                        isOn: Binding(
                            get: { renderingSettingsStore.showLodDebug },
                            set: { renderingSettingsStore.setShowLodDebug($0) }
                        ),
                        summary: "A debug overlay, not a default HUD element. Telemetry verbosity does not toggle it — the two are independent.",
                        accessibilityLabelOverride: "Show L O D debug overlay",
                        accessibilityIdentifier: "settings_lod_debug_toggle"
                    )
                    if renderingSettingsStore.showLodDebug {
                        LodDebugOverlayView()
                        Text(LocalizedStringKey("shell.lod.the_overlay_is_shown_here"))
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
                .accessibilityIdentifier("settings_lod_debug_disclosure")

                DisclosureGroup(L10n.Shell.Ui.motionSmoothingComingWith3dView.key, isExpanded: $showMotionSmoothingDisclosure) {
                    motionSmoothingRows
                }
                .accessibilityIdentifier("settings_motion_smoothing_disclosure")
            } header: {
                Text(LocalizedStringKey("settings.graphics.advanced_debug"))
                    .accessibilityAddTraits(.isHeader)
            }

            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.Shell.Graphics.nameTagsMode.key)
                        .linkpointFont(.headline)
                        .linkpointHeading(.h3)
                    Picker(L10n.Shell.Graphics.nameTagsMode.key, selection: Binding(
                        get: { nameTagSettings.nameTagMode },
                        set: { next in
                            var updated = nameTagSettings
                            updated.nameTagMode = next
                            commitNameTags(updated)
                        }
                    )) {
                        ForEach(NameTagDisplayMode.allCases) { mode in
                            Text(nameTagModeTitle(mode).key)
                                .tag(mode)
                                .accessibilityIdentifier("settings_nametags_mode_\(mode.rawValue)")
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel(L10n.Shell.Graphics.nameTagsMode.key)
                }

                AccessibleSwitchRow(
                    title: L10n.Shell.Graphics.nameTagsShowUsername.localized(in: locale),
                    isOn: Binding(
                        get: { nameTagSettings.showUsername },
                        set: { next in
                            var updated = nameTagSettings
                            updated.showUsername = next
                            commitNameTags(updated)
                        }
                    ),
                    accessibilityIdentifier: "settings_nametags_show_username_toggle"
                )
                .disabled(nameTagSettings.nameTagMode == .off)

                AccessibleSwitchRow(
                    title: L10n.Shell.Graphics.nameTagsShowDistance.localized(in: locale),
                    isOn: Binding(
                        get: { nameTagSettings.showDistance },
                        set: { next in
                            var updated = nameTagSettings
                            updated.showDistance = next
                            commitNameTags(updated)
                        }
                    ),
                    accessibilityIdentifier: "settings_nametags_show_distance_toggle"
                )
                .disabled(nameTagSettings.nameTagMode == .off)

                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.Shell.Graphics.nameTagsFriendColor.key)
                        .linkpointFont(.headline)
                        .linkpointHeading(.h3)
                    Picker(L10n.Shell.Graphics.nameTagsFriendColor.key, selection: Binding(
                        get: { nameTagSettings.friendColor },
                        set: { next in
                            var updated = nameTagSettings
                            updated.friendColor = next
                            commitNameTags(updated)
                        }
                    )) {
                        ForEach(FriendNameTagColor.allCases) { color in
                            Text(friendColorTitle(color).key)
                                .tag(color)
                                .accessibilityIdentifier("settings_nametags_friend_color_\(color.rawValue)")
                        }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityLabel(L10n.Shell.Graphics.nameTagsFriendColor.key)
                }
                .disabled(nameTagSettings.nameTagMode == .off)

                AccessibleSwitchRow(
                    title: L10n.Shell.Graphics.nameTagsShowHoverText.localized(in: locale),
                    isOn: Binding(
                        get: { nameTagSettings.showHoverText },
                        set: { next in
                            var updated = nameTagSettings
                            updated.showHoverText = next
                            commitNameTags(updated)
                        }
                    ),
                    accessibilityIdentifier: "settings_nametags_show_hover_text_toggle"
                )

                AccessibleLabeledSlider(
                    label: L10n.Shell.Graphics.nameTagsMaxDistance.localized(in: locale),
                    value: $nameTagMaxDistanceDraft,
                    range: WorldBillboardLabelSettings.minMaxDistanceMeters ... WorldBillboardLabelSettings.maxMaxDistanceMeters,
                    step: 4,
                    enabled: nameTagSettings.isAnyLabelEnabled,
                    accessibilityIdentifier: "settings_nametags_max_distance_slider",
                    onEditingChanged: { editing in
                        if !editing {
                            var updated = nameTagSettings
                            updated.maxDistanceMeters = nameTagMaxDistanceDraft
                            commitNameTags(updated)
                        }
                    },
                    formatValue: { "\(Int($0.rounded())) m" }
                )
            } header: {
                Text(L10n.Shell.Graphics.nameTagsSection.key)
                    .accessibilityAddTraits(.isHeader)
            } footer: {
                Text(L10n.Shell.Graphics.nameTagsFooter.key)
                    .linkpointFont(.footnote)
            }

            Button(L10n.Shell.Graphics.resetGraphicsToRecommendedMid.key) {
                commit(prefs.resetToRecommended())
                // A hand-picked preset re-pins the
                // adaptive-quality ceiling (mirror cycle 142).
                renderingSettingsStore.noteUserPreset(.recommended)
            }
            .accessibilityIdentifier("settings_graphics_reset_button")
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .onAppear {
            dataSaverMonitor.refreshThermalPowerGuidance()
            prefs = renderingSettingsStore.graphicsRenderPreferences
            qualityLevelDraft = Float(WorldRenderOptimization.nearestPresetLevel(
                prefs.snapshot(shadowDetail: renderingSettingsStore.shadowDetail, glowOn: renderingSettingsStore.glowOn)
            ))
            drawDistanceDraft = prefs.drawDistanceMeters
            maxObjectsDraft = Float(prefs.maxDrawnObjects)
            lodFactorDraft = prefs.lodFactor
            godRaysIntensityDraft = prefs.auroraGodRaysIntensity
            skyAuroraIntensityDraft = prefs.auroraSkyIntensity
            fogDensityDraft = prefs.auroraFogDensityMultiplier
            bloomStrengthDraft = prefs.auroraBloomStrength
            nameTagSettings = renderingSettingsStore.nameTagSettings
            nameTagMaxDistanceDraft = nameTagSettings.maxDistanceMeters
        }
        .onChange(of: renderingSettingsStore.shadowDetail) { _, _ in
            qualityLevelDraft = Float(sliderLevel)
        }
        .onChange(of: renderingSettingsStore.glowOn) { _, _ in
            qualityLevelDraft = Float(sliderLevel)
        }
        .alert(L10n.Shell.Ui.saveGraphicsPreset.key, isPresented: $showSavePresetDialog) {
            TextField(L10n.Shell.Graphics.presetNameEGClubbing.key, text: $newPresetName)
            Button(L10n.Common.save.key) {
                let name = SavedGraphicsPresetCodec.sanitizeName(newPresetName)
                guard !name.isEmpty else { return }
                var updated = prefs
                updated.savedPresets.removeAll { $0.name.lowercased() == name.lowercased() }
                updated.savedPresets.append(SavedGraphicsPreset(name: name, snapshot: snapshot))
                commit(updated)
                showSavePresetDialog = false
            }
            .accessibilityIdentifier("settings_save_preset_confirm")
            Button(L10n.Common.cancel.key, role: .cancel) {
                showSavePresetDialog = false
            }
            .accessibilityIdentifier("settings_save_preset_cancel")
        } message: {
            Text(L10n.Shell.Graphics.storeYourCurrentDrawDistance.key)
        }
        .linkpointSheetChrome(
            title: L10n.Shell.Typed.Sheet.graphicsAndQuality,
            embeddedInNavigationStack: embeddedInNavigationStack
        )
    }

    private var appleThermalPowerBadgeColor: Color {
        switch dataSaverMonitor.thermalPowerGuidance.mode {
        case .ecoCap30Fps:
            return theme.statusColor(.warning, colourblindPreset: colourblindPreset, highContrast: highContrast)
        case .thermalFairBalanced:
            return theme.statusColor(.warning, colourblindPreset: colourblindPreset, highContrast: highContrast)
        case .nativeUnconstrained:
            return theme.statusColor(.positive, colourblindPreset: colourblindPreset, highContrast: highContrast)
        }
    }

    private var appleThermalPowerBadgeIcon: String {
        switch dataSaverMonitor.thermalPowerGuidance.mode {
        case .ecoCap30Fps:
            return dataSaverMonitor.thermalPowerGuidance.isLowPowerModeEnabled ? "battery.25" : "thermometer.high"
        case .thermalFairBalanced:
            return "thermometer.medium"
        case .nativeUnconstrained:
            return "bolt.fill"
        }
    }

    private var appleThermalPowerBadgeRow: some View {
        let guidance = dataSaverMonitor.thermalPowerGuidance
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Text(L10n.Shell.Ui.appleThermalPowerPerformance.key)
                    .linkpointFont(.subheadline)
                Spacer()
                Label(guidance.badgeText, systemImage: appleThermalPowerBadgeIcon)
                    .linkpointFont(.caption)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        Capsule()
                            .fill(appleThermalPowerBadgeColor.opacity(0.18))
                    )
                    .foregroundStyle(appleThermalPowerBadgeColor)
            }
            Text(guidance.detailText)
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
        }
        .frame(minHeight: CellularDataSaverPolicy.minTouchTargetPt, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(guidance.voiceOverLabel)
        .accessibilityIdentifier("settings_apple_thermal_power_badge")
    }

    @ViewBuilder
    private var motionSmoothingRows: some View {
        MotionSmoothingControlRows()
        VStack(alignment: .leading, spacing: 4) {
            Text(AppLocalization.string("motion.honest_line_note", locale: locale, placeholders: ["honest": MotionInterpolation.m2HonestLine, "capability": MotionInterpolation.capabilityKey, "state": AppLocalization.string(renderingSettingsStore.motionInterpolationAvailable ? "common.available" : "common.unavailable", locale: locale)]))
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
            Text(AppLocalization.string("motion.tick_state_value", locale: locale, placeholders: ["state": renderingSettingsStore.motionTickStateLabel]))
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
            Text(LocalizedStringKey("shell.motion.own_avatar_is_never_predicted"))
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
        }
    }

    private func beaconCategoryLabel(for category: BeaconCategory) -> String {
        switch category {
        case .physical:
            return L10n.Shell.Beacons.physicalObjects.localized(in: locale)
        case .scripted:
            return L10n.Shell.Beacons.scriptedObjects.localized(in: locale)
        case .touchOnly:
            return L10n.Shell.Beacons.touchOnlyObjects.localized(in: locale)
        case .sound:
            return L10n.Shell.Beacons.soundSources.localized(in: locale)
        case .particles:
            return L10n.Shell.Beacons.particleSources.localized(in: locale)
        case .media:
            return L10n.Shell.Beacons.mediaSources.localized(in: locale)
        }
    }
}

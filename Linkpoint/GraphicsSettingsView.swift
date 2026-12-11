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
//   `UIScreen.maximumFramesPerSecond`) — no invented battery API.
// - Haptics: the toggle is DISABLED with the honest line. The
//   pref key is persisted (default on, trunk parity) but iOS has
//   no haptics infra (O115.1) and nothing here performs haptics.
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
    @EnvironmentObject private var bridge: SessionBridge
    @State private var prefs: GraphicsRenderPreferences = .default
    @State private var showSavePresetDialog = false
    @State private var newPresetName = ""
    // Slider drafts (the `LodSettingsView` pattern): the slider binds
    // to the draft so the thumb tracks the drag, and the draft
    // commits into `prefs` when the drag ends.
    @State private var qualityLevelDraft: Double = Double(GraphicsPreset.recommended.rawValue)
    @State private var drawDistanceDraft: Double = Double(GraphicsRenderPreferences.default.drawDistanceMeters)
    @State private var maxObjectsDraft: Double = Double(GraphicsRenderPreferences.default.maxDrawnObjects)
    @State private var lodFactorDraft: Double = Double(GraphicsRenderPreferences.default.lodFactor)
    // Aurora atmosphere drafts (mirror cycle 181, Android c6c98df0
    // `GraphicsSettingsSection.kt` LIGHTING tab): same commit-on-
    // edit-end pattern as the other sliders.
    @State private var godRaysIntensityDraft: Double = Double(GraphicsRenderPreferences.default.auroraGodRaysIntensity)
    @State private var skyAuroraIntensityDraft: Double = Double(GraphicsRenderPreferences.default.auroraSkyIntensity)
    @State private var fogDensityDraft: Double = Double(GraphicsRenderPreferences.default.auroraFogDensityMultiplier)
    @State private var bloomStrengthDraft: Double = Double(GraphicsRenderPreferences.default.auroraBloomStrength)

    private var snapshot: GraphicsQualitySnapshot {
        prefs.snapshot(shadowDetail: bridge.shadowDetail, glowOn: bridge.glowOn)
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

    private var liveVSyncDecision: VSyncDecision {
        let power = DevicePowerState.current(appBatterySaver: prefs.batterySaverEnabled)
        return AdaptiveVSyncController().resolve(
            mode: prefs.vsyncMode,
            displayRefreshHz: DevicePowerState.currentDisplayRefreshHz(),
            power: power
        )
    }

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
        drawDistanceDraft = Double(prefs.drawDistanceMeters)
        maxObjectsDraft = Double(prefs.maxDrawnObjects)
        lodFactorDraft = Double(prefs.lodFactor)
        godRaysIntensityDraft = Double(prefs.auroraGodRaysIntensity)
        skyAuroraIntensityDraft = Double(prefs.auroraSkyIntensity)
        fogDensityDraft = Double(prefs.auroraFogDensityMultiplier)
        bloomStrengthDraft = Double(prefs.auroraBloomStrength)
        qualityLevelDraft = Double(WorldRenderOptimization.nearestPresetLevel(snapshot))
        bridge.updateGraphicsRenderPreferences(prefs)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(L10n.Shell.Graphics.switchBetweenFullMetalFilament.key)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Picker(L10n.Shell.Graphics.v3dRenderEngine2.key, selection: Binding(
                        get: { RenderBackend.byKey(prefs.renderBackendKey) },
                        set: { next in
                            var updated = prefs
                            updated.renderBackendKey = next.key
                            prefs = updated.clamped()
                            bridge.setRenderBackend(next)
                        }
                    )) {
                        ForEach(RenderBackend.allCases, id: \.self) { backend in
                            Text(backend.label)
                                .tag(backend)
                                .accessibilityIdentifier("settings_render_engine_\(backend.key)")
                        }
                    }
                    .pickerStyle(.inline)
                    .accessibilityLabel(L10n.Shell.Graphics.v3dRenderEngine2.key)
                    Text(bridge.renderBackendStatus.statusLine)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("settings_render_engine_status")
                    if bridge.renderBackendStatus.fallbackOccurred,
                       let reason = bridge.renderBackendStatus.fallbackReason {
                        Text(reason)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text(L10n.Shell.Graphics.v3dRenderEngine.key)
                } footer: {
                    Text(L10n.Shell.Graphics.theMetalWorldViewDoes.key)
                }

                Section {
                    Toggle("Battery Saver", isOn: Binding(
                        get: { prefs.batterySaverEnabled },
                        set: { next in
                            var updated = prefs
                            updated.batterySaverEnabled = next
                            commit(updated)
                        }
                    ))
                    .accessibilityIdentifier("settings_battery_saver_toggle")
                    Text(prefs.batterySaverEnabled
                        ? "Active — 3D resolution reduced (50%–72% scale) and framerate capped at 30 FPS to extend battery life."
                        : "Off — reduces 3D render resolution and caps framerate to 30 FPS for power efficiency.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L10n.Shell.Graphics.vSyncFramePacing.key)
                            .font(.headline)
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
                        Text("\(prefs.vsyncMode.summary). Live target: \(liveVSyncDecision.statusBadge) (\(livePowerLabel)).")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("settings_vsync_live_summary")
                    }
                } header: {
                    Text(L10n.Shell.Graphics.powerEfficiencyAdaptiveVSync.key)
                } footer: {
                    Text(L10n.Shell.Graphics.batterySaverCapsTheFrame.key)
                }

                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(L10n.Shell.Graphics.performanceVsQuality.key)
                            Spacer()
                            Text(exactPreset?.label ?? "Custom (\(GraphicsPreset.byLevel(sliderLevel).label))")
                                .font(.body.monospacedDigit())
                        }
                        Slider(
                            value: $qualityLevelDraft,
                            in: 0...Double(GraphicsPreset.allCases.count - 1),
                            step: 1,
                            onEditingChanged: { editing in
                                if !editing {
                                    let picked = GraphicsPreset.byLevel(Int(qualityLevelDraft.rounded()))
                                    commit(prefs.applyingPreset(picked))
                                    // A hand-picked preset re-pins the
                                    // adaptive-quality ceiling (mirror
                                    // cycle 142).
                                    bridge.noteUserPreset(picked)
                                    qualityLevelDraft = Double(sliderLevel)
                                }
                            }
                        )
                        .accessibilityLabel(L10n.Settings.graphicsQuality.key)
                        .accessibilityIdentifier("settings_graphics_quality_slider")
                        Text(exactPreset?.summary ?? "Custom settings — move slider or pick a tier to apply a standard Second Life quality profile.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(GraphicsPreset.allCases, id: \.self) { preset in
                                Button(preset.shortLabel) {
                                    commit(prefs.applyingPreset(preset))
                                    // A hand-picked preset re-pins the
                                    // adaptive-quality ceiling (mirror
                                    // cycle 142 — the PC's
                                    // `applyGraphicsPresetFromUi`).
                                    bridge.noteUserPreset(preset)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .tint(exactPreset == preset ? .accentColor : nil)
                                .accessibilityIdentifier("settings_graphics_preset_\(preset.key)")
                            }
                        }
                    }
                } header: {
                    Text(L10n.Shell.Graphics.qualityAndSpeedLowTo.key)
                } footer: {
                    Text("\(statusLabel) · \(Int(prefs.drawDistanceMeters))m draw · \(prefs.maxDrawnObjects) objs · \(String(format: "%.2fx", prefs.lodFactor)) LOD\(prefs.batterySaverEnabled ? " · Battery Saver (30 FPS)" : "")")
                }

                Section {
                    Toggle(L10n.Shell.Graphics.adaptiveQuality.key, isOn: Binding(
                        get: { prefs.adaptiveQualityEnabled },
                        set: { next in
                            var updated = prefs
                            updated.adaptiveQualityEnabled = next
                            commit(updated)
                        }
                    ))
                    .accessibilityIdentifier("settings_adaptive_quality_toggle")
                    Text(prefs.adaptiveQualityEnabled
                        ? "\(bridge.adaptiveQualityStatus). Steps the quality preset down on sustained low FPS (below 24) and back up on sustained headroom (above 55) — never above the preset you chose. The Metal world view does not exist yet, so no frame-rate samples arrive and the level stays at your preset until the renderer leg wires the feed."
                        : "Off — your quality preset is never changed automatically. Turn it on to let the viewer step the preset down on sustained low FPS (below 24) and back up on sustained headroom (above 55), never above the preset you chose.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("settings_adaptive_quality_summary")
                } header: {
                    Text(L10n.Shell.Graphics.adaptiveQualityDeltafps.key)
                } footer: {
                    Text(L10n.Shell.Graphics.mirroringLinkpointPcBe19cf5bSlice.key)
                }

                Section {
                    HStack {
                        Text("Saved Graphics Presets (\(prefs.savedPresets.count)/\(SavedGraphicsPresetCodec.maxSavedPresets))")
                        Spacer()
                        Button(L10n.Common.save.key) {
                            newPresetName = activeSavedPreset?.name ?? ""
                            showSavePresetDialog = true
                        }
                        .accessibilityIdentifier("settings_graphics_save_preset")
                    }
                    if prefs.savedPresets.isEmpty {
                        Text(L10n.Shell.Graphics.saveCustomGraphicsProfilesE.key)
                            .font(.footnote)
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
                                        .font(.footnote)
                                        .foregroundStyle(.secondary)
                                }
                                Button(role: .destructive) {
                                    var updated = prefs
                                    updated.savedPresets.removeAll { $0.name.lowercased() == preset.name.lowercased() }
                                    commit(updated)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .accessibilityLabel("Delete saved preset \(preset.name)")
                                .accessibilityIdentifier("settings_delete_preset_\(preset.name.lowercased().replacingOccurrences(of: " ", with: "_"))")
                            }
                        }
                    }
                } header: {
                    Text(L10n.Shell.Graphics.savedGraphicsPresets.key)
                }

                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Draw Distance")
                            Spacer()
                            Text("\(Int(drawDistanceDraft)) m")
                                .font(.body.monospacedDigit())
                                .accessibilityLabel("Draw distance \(Int(drawDistanceDraft)) metres")
                        }
                        Slider(
                            value: $drawDistanceDraft,
                            in: Double(WorldRenderOptimization.minDrawDistanceMeters)...Double(WorldRenderOptimization.maxDrawDistanceMeters),
                            step: 1,
                            onEditingChanged: { editing in
                                if !editing {
                                    var updated = prefs
                                    updated.drawDistanceMeters = WorldRenderOptimization.clampDrawDistance(Float(drawDistanceDraft))
                                    commit(updated)
                                }
                            }
                        )
                        .accessibilityLabel(L10n.Settings.drawDistance.key)
                        .accessibilityIdentifier("settings_draw_distance_slider")
                        Text(L10n.Shell.Graphics.visibilityHorizonForPrimsMeshes.key)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(L10n.Shell.Graphics.maxRenderedObjects.key)
                            Spacer()
                            Text("\(Int(maxObjectsDraft))")
                                .font(.body.monospacedDigit())
                        }
                        Slider(
                            value: $maxObjectsDraft,
                            in: Double(WorldRenderOptimization.minDrawnObjects)...Double(WorldRenderOptimization.maxDrawnObjects),
                            step: 10,
                            onEditingChanged: { editing in
                                if !editing {
                                    var updated = prefs
                                    updated.maxDrawnObjects = WorldRenderOptimization.clampMaxObjects(Int(maxObjectsDraft.rounded()))
                                    commit(updated)
                                }
                            }
                        )
                        .accessibilityLabel("Max rendered objects")
                        .accessibilityIdentifier("settings_max_objects_slider")
                        Text(L10n.Shell.Graphics.capsSimultaneousVisibleObjectsClosest.key)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Toggle(L10n.Shell.Graphics.dynamicResolutionScaling.key, isOn: Binding(
                        get: { prefs.dynamicResolutionEnabled || prefs.batterySaverEnabled },
                        set: { next in
                            var updated = prefs
                            updated.dynamicResolutionEnabled = next
                            commit(updated)
                        }
                    ))
                    .disabled(prefs.batterySaverEnabled)
                    .accessibilityIdentifier("settings_dynamic_res_toggle")
                    Text(prefs.batterySaverEnabled
                        ? "Managed by Battery Saver — 3D render scale capped at 50%–72% and 30 FPS."
                        : prefs.dynamicResolutionEnabled
                            ? "Automatically adjusts GPU render scale under heavy scenes to hold smooth FPS."
                            : "Off — always renders at native viewport resolution.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Toggle(L10n.Shell.Graphics.predictiveTexturePreloading.key, isOn: Binding(
                        get: { prefs.predictiveTexturePreloading },
                        set: { next in
                            var updated = prefs
                            updated.predictiveTexturePreloading = next
                            commit(updated)
                        }
                    ))
                    .accessibilityIdentifier("settings_predictive_preload_toggle")
                    Text(prefs.predictiveTexturePreloading
                        ? "Active — preloads low-res mipmaps (32–128px) in the expanded frustum before objects enter view."
                        : "Off — textures load only after objects enter the active viewport.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text(L10n.Shell.Graphics.general.key)
                }

                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(L10n.Shell.Graphics.objectMeshDetailLodFactor.key)
                            Spacer()
                            Text(String(format: "%.2fx", lodFactorDraft))
                                .font(.body.monospacedDigit())
                        }
                        Slider(
                            value: $lodFactorDraft,
                            in: Double(WorldRenderOptimization.minLodFactor)...Double(WorldRenderOptimization.maxLodFactor),
                            step: 0.05,
                            onEditingChanged: { editing in
                                if !editing {
                                    var updated = prefs
                                    updated.lodFactor = WorldRenderOptimization.clampLodFactor(Float(lodFactorDraft))
                                    commit(updated)
                                }
                            }
                        )
                        .accessibilityLabel("Object and mesh detail L O D factor")
                        .accessibilityIdentifier("settings_lod_factor_slider")
                        Text(L10n.Shell.Graphics.matchesRendervolumelodfactor05x4.key)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Toggle(L10n.Shell.Graphics.hapticFeedback.key, isOn: .constant(prefs.hapticFeedbackEnabled))
                        .disabled(true)
                        .accessibilityLabel("Haptic feedback, disabled")
                    Text(L10n.Shell.Graphics.hapticFeedbackIsNotAvailable.key)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    Toggle(L10n.Shell.Graphics.progressiveAvatarLoadIn.key, isOn: Binding(
                        get: { prefs.auroraProgressiveAvatarStreaming },
                        set: { next in
                            var updated = prefs
                            updated.auroraProgressiveAvatarStreaming = next
                            commit(updated)
                        }
                    ))
                    .accessibilityIdentifier("settings_progressive_avatar_toggle")
                    Text(L10n.Shell.Graphics.streamsYourAvatarNearbyResidents.key)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text(L10n.Shell.Graphics.meshAvatars.key)
                } footer: {
                    Text(L10n.Shell.Graphics.shadowDetailGlowVramBudget.key)
                }

                Section {
                    Toggle(L10n.Shell.Graphics.sunMoonGodRays.key, isOn: Binding(
                        get: { prefs.auroraGodRaysEnabled },
                        set: { next in
                            var updated = prefs
                            updated.auroraGodRaysEnabled = next
                            commit(updated)
                        }
                    ))
                    .accessibilityIdentifier("settings_god_rays_toggle")
                    Text(L10n.Shell.Graphics.crepuscularRadialLightShaftsAround.key)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if prefs.auroraGodRaysEnabled {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(L10n.Shell.Graphics.godRayIntensity.key)
                                Spacer()
                                Text("\(Int(godRaysIntensityDraft * 100))%")
                                    .font(.body.monospacedDigit())
                            }
                            Slider(
                                value: $godRaysIntensityDraft,
                                in: 0...1,
                                step: 0.01,
                                onEditingChanged: { editing in
                                    if !editing {
                                        var updated = prefs
                                        updated.auroraGodRaysIntensity = Float(godRaysIntensityDraft)
                                        commit(updated)
                                    }
                                }
                            )
                            .accessibilityLabel("God-ray intensity")
                            .accessibilityIdentifier("settings_god_rays_intensity")
                        }
                    }
                    Toggle(L10n.Shell.Graphics.nightTwilightSkyAurora.key, isOn: Binding(
                        get: { prefs.auroraSkyEnabled },
                        set: { next in
                            var updated = prefs
                            updated.auroraSkyEnabled = next
                            commit(updated)
                        }
                    ))
                    .accessibilityIdentifier("settings_sky_aurora_toggle")
                    Text(L10n.Shell.Graphics.animatedNorthernLightsCurtainsAcross.key)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                    if prefs.auroraSkyEnabled {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text(L10n.Shell.Graphics.skyAuroraIntensity.key)
                                Spacer()
                                Text("\(Int(skyAuroraIntensityDraft * 100))%")
                                    .font(.body.monospacedDigit())
                            }
                            Slider(
                                value: $skyAuroraIntensityDraft,
                                in: 0...1,
                                step: 0.01,
                                onEditingChanged: { editing in
                                    if !editing {
                                        var updated = prefs
                                        updated.auroraSkyIntensity = Float(skyAuroraIntensityDraft)
                                        commit(updated)
                                    }
                                }
                            )
                            .accessibilityLabel("Sky aurora intensity")
                            .accessibilityIdentifier("settings_sky_aurora_intensity")
                        }
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(L10n.Shell.Graphics.atmosphericFogDensity.key)
                            Spacer()
                            Text(String(format: "%.2fx", fogDensityDraft))
                                .font(.body.monospacedDigit())
                        }
                        Slider(
                            value: $fogDensityDraft,
                            in: 0...2,
                            step: 0.01,
                            onEditingChanged: { editing in
                                if !editing {
                                    var updated = prefs
                                    updated.auroraFogDensityMultiplier = Float(fogDensityDraft)
                                    commit(updated)
                                }
                            }
                        )
                        .accessibilityLabel("Atmospheric fog density")
                        .accessibilityIdentifier("settings_fog_density_slider")
                        Text(L10n.Shell.Graphics.scalesHeightAwareAtmosphericHaze.key)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(L10n.Shell.Graphics.bloomGlowStrength.key)
                            Spacer()
                            Text(String(format: "%.2fx", bloomStrengthDraft))
                                .font(.body.monospacedDigit())
                        }
                        Slider(
                            value: $bloomStrengthDraft,
                            in: 0...1.5,
                            step: 0.01,
                            onEditingChanged: { editing in
                                if !editing {
                                    var updated = prefs
                                    updated.auroraBloomStrength = Float(bloomStrengthDraft)
                                    commit(updated)
                                }
                            }
                        )
                        .disabled(!bridge.glowOn)
                        .accessibilityLabel("Bloom glow strength")
                        .accessibilityIdentifier("settings_bloom_strength_slider")
                        Text(bridge.glowOn
                            ? "Adjusts bloom intensity in Filament on Metal."
                            : "Enable Glow / Bloom above to apply bloom strength.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text(L10n.Shell.Graphics.auroraAtmosphereShaders.key)
                } footer: {
                    Text(L10n.Shell.Graphics.mirrorCycle181AndroidC6c98df0.key)
                }

                Button(L10n.Shell.Graphics.resetGraphicsToRecommendedMid.key) {
                    commit(prefs.resetToRecommended())
                    // A hand-picked preset re-pins the
                    // adaptive-quality ceiling (mirror cycle 142).
                    bridge.noteUserPreset(.recommended)
                }
                .accessibilityIdentifier("settings_graphics_reset_button")
            }
            .navigationTitle("Graphics & Quality")
            .onAppear {
                prefs = bridge.graphicsRenderPreferences
                qualityLevelDraft = Double(WorldRenderOptimization.nearestPresetLevel(
                    prefs.snapshot(shadowDetail: bridge.shadowDetail, glowOn: bridge.glowOn)))
                drawDistanceDraft = Double(prefs.drawDistanceMeters)
                maxObjectsDraft = Double(prefs.maxDrawnObjects)
                lodFactorDraft = Double(prefs.lodFactor)
                godRaysIntensityDraft = Double(prefs.auroraGodRaysIntensity)
                skyAuroraIntensityDraft = Double(prefs.auroraSkyIntensity)
                fogDensityDraft = Double(prefs.auroraFogDensityMultiplier)
                bloomStrengthDraft = Double(prefs.auroraBloomStrength)
            }
            .alert("Save Graphics Preset", isPresented: $showSavePresetDialog) {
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
        }
    }
}

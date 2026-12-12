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
    @EnvironmentObject private var bridge: SessionBridge
    @State private var prefs: GraphicsRenderPreferences = .default
    @State private var showSavePresetDialog = false
    @State private var newPresetName = ""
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
        drawDistanceDraft = prefs.drawDistanceMeters
        maxObjectsDraft = Float(prefs.maxDrawnObjects)
        lodFactorDraft = prefs.lodFactor
        godRaysIntensityDraft = prefs.auroraGodRaysIntensity
        skyAuroraIntensityDraft = prefs.auroraSkyIntensity
        fogDensityDraft = prefs.auroraFogDensityMultiplier
        bloomStrengthDraft = prefs.auroraBloomStrength
        qualityLevelDraft = Float(WorldRenderOptimization.nearestPresetLevel(snapshot))
        bridge.updateGraphicsRenderPreferences(prefs)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Switch between full Metal (Filament PBR) and Reduced Metal — the graceful-degradation tier for devices where full Metal cannot start. Metal is the only Apple backend; there is no OpenGL ES port.")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                    Picker("3D render engine", selection: Binding(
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
                                .linkpointFont(.body)
                                .tag(backend)
                                .accessibilityIdentifier("settings_render_engine_\(backend.key)")
                        }
                    }
                    .pickerStyle(.inline)
                    .accessibilityLabel("3D render engine")
                    Text(bridge.renderBackendStatus.statusLine)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("settings_render_engine_status")
                        .linkpointPoliteStatus(bridge.renderBackendStatus.statusLine)
                    if bridge.renderBackendStatus.fallbackOccurred,
                       let reason = bridge.renderBackendStatus.fallbackReason {
                        Text(reason)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("3D Render Engine")
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    Text("The Metal world view does not exist yet, so the choice persists and the renderer leg applies it (O116.5). Changing the engine tears the world view down and remounts it — no relog.")
                        .linkpointFont(.footnote)
                }

                Section {
                    AccessibleSwitchRow(
                        title: "Battery Saver",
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
                            : "Off — reduces 3D render resolution and caps framerate to 30 FPS for power efficiency."
                    )
                    .accessibilityIdentifier("settings_battery_saver_toggle")
                    VStack(alignment: .leading, spacing: 4) {
                        Text("V-Sync & Frame Pacing")
                            .linkpointFont(.headline)
                            .accessibilityAddTraits(.isHeader)
                        Picker("V-Sync mode", selection: Binding(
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
                        .accessibilityLabel("V-Sync mode")
                        Text("\(prefs.vsyncMode.summary). Live target: \(liveVSyncDecision.statusBadge) (\(livePowerLabel)).")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("settings_vsync_live_summary")
                            .linkpointPoliteStatus("\(prefs.vsyncMode.summary). Live target: \(liveVSyncDecision.statusBadge)")
                    }
                } header: {
                    Text("Power Efficiency & Adaptive V-Sync")
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    Text("Battery Saver caps the frame rate at 30 FPS and forces 50%–72% render scale in every V-Sync mode. Low Power Mode and thermal state are read from iOS, not invented.")
                        .linkpointFont(.footnote)
                }

                Section {
                    AccessibleLabeledSlider(
                        label: "Performance vs. Quality",
                        value: $qualityLevelDraft,
                        range: 0...Float(GraphicsPreset.allCases.count - 1),
                        unit: .integer,
                        step: 1,
                        formattedValueOverride: exactPreset?.label ?? "Custom (\(GraphicsPreset.byLevel(sliderLevel).label))",
                        summary: exactPreset?.summary ?? "Custom settings — move slider or pick a tier to apply a standard Second Life quality profile.",
                        onEditingChanged: { editing in
                            if !editing {
                                let picked = GraphicsPreset.byLevel(Int(qualityLevelDraft.rounded()))
                                commit(prefs.applyingPreset(picked))
                                // A hand-picked preset re-pins the
                                // adaptive-quality ceiling (mirror
                                // cycle 142).
                                bridge.noteUserPreset(picked)
                                qualityLevelDraft = Float(sliderLevel)
                            }
                        }
                    )
                    .accessibilityIdentifier("settings_graphics_quality_slider")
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
                                .accessibilityAddTraits(exactPreset == preset ? .isSelected : [])
                                .accessibilityIdentifier("settings_graphics_preset_\(preset.key)")
                            }
                        }
                    }
                } header: {
                    Text("Quality and Speed (Low to Ultra)")
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    Text("\(statusLabel) · \(Int(prefs.drawDistanceMeters))m draw · \(prefs.maxDrawnObjects) objs · \(String(format: "%.2fx", prefs.lodFactor)) LOD\(prefs.batterySaverEnabled ? " · Battery Saver (30 FPS)" : "")")
                        .linkpointFont(.footnote)
                }

                Section {
                    AccessibleSwitchRow(
                        title: "Adaptive quality",
                        isOn: Binding(
                            get: { prefs.adaptiveQualityEnabled },
                            set: { next in
                                var updated = prefs
                                updated.adaptiveQualityEnabled = next
                                commit(updated)
                            }
                        )
                    )
                    .accessibilityIdentifier("settings_adaptive_quality_toggle")
                    Text(prefs.adaptiveQualityEnabled
                        ? "\(bridge.adaptiveQualityStatus). Steps the quality preset down on sustained low FPS (below 24) and back up on sustained headroom (above 55) — never above the preset you chose. The Metal world view does not exist yet, so no frame-rate samples arrive and the level stays at your preset until the renderer leg wires the feed."
                        : "Off — your quality preset is never changed automatically. Turn it on to let the viewer step the preset down on sustained low FPS (below 24) and back up on sustained headroom (above 55), never above the preset you chose.")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("settings_adaptive_quality_summary")
                        .linkpointPoliteStatus(prefs.adaptiveQualityEnabled ? bridge.adaptiveQualityStatus : nil)
                } header: {
                    Text("Adaptive Quality (DeltaFPS)")
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    Text("Mirroring linkpoint-pc be19cf5b slice 5. A step needs 6 low samples to drop (about 3 s at ~2 samples/sec), 20 high samples to restore, and a 10-sample cooldown after every change — a single busy frame never flaps the settings.")
                        .linkpointFont(.footnote)
                }

                Section {
                    HStack {
                        Text("Saved Graphics Presets (\(prefs.savedPresets.count)/\(SavedGraphicsPresetCodec.maxSavedPresets))")
                            .linkpointFont(.body)
                        Spacer()
                        Button("Save") {
                            newPresetName = activeSavedPreset?.name ?? ""
                            showSavePresetDialog = true
                        }
                        .accessibilityIdentifier("settings_graphics_save_preset")
                    }
                    if prefs.savedPresets.isEmpty {
                        Text("Save custom graphics profiles (e.g. Clubbing, Sailing, Photography) to switch in one tap.")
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
                                    Text("Active")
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
                                .accessibilityLabel("Delete saved preset \(preset.name)")
                                .accessibilityIdentifier("settings_delete_preset_\(preset.name.lowercased().replacingOccurrences(of: " ", with: "_"))")
                            }
                        }
                    }
                } header: {
                    Text("Saved Graphics Presets")
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    AccessibleLabeledSlider(
                        label: "Draw Distance",
                        value: $drawDistanceDraft,
                        range: WorldRenderOptimization.minDrawDistanceMeters...WorldRenderOptimization.maxDrawDistanceMeters,
                        unit: .meters,
                        step: 1,
                        summary: "Visibility horizon for prims, meshes, and residents (32m–512m, SL standard).",
                        onEditingChanged: { editing in
                            if !editing {
                                var updated = prefs
                                updated.drawDistanceMeters = WorldRenderOptimization.clampDrawDistance(drawDistanceDraft)
                                commit(updated)
                            }
                        }
                    )
                    .accessibilityIdentifier("settings_draw_distance_slider")
                    AccessibleLabeledSlider(
                        label: "Max Rendered Objects",
                        value: $maxObjectsDraft,
                        range: Float(WorldRenderOptimization.minDrawnObjects)...Float(WorldRenderOptimization.maxDrawnObjects),
                        unit: .integer,
                        step: 10,
                        summary: "Caps simultaneous visible objects closest to the camera to prevent CPU/GPU stalls.",
                        onEditingChanged: { editing in
                            if !editing {
                                var updated = prefs
                                updated.maxDrawnObjects = WorldRenderOptimization.clampMaxObjects(Int(maxObjectsDraft.rounded()))
                                commit(updated)
                            }
                        }
                    )
                    .accessibilityIdentifier("settings_max_objects_slider")
                    AccessibleSwitchRow(
                        title: "Dynamic resolution scaling",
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
                        enabled: !prefs.batterySaverEnabled
                    )
                    .accessibilityIdentifier("settings_dynamic_res_toggle")
                    AccessibleSwitchRow(
                        title: "Predictive Texture Preloading",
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
                            : "Off — textures load only after objects enter the active viewport."
                    )
                    .accessibilityIdentifier("settings_predictive_preload_toggle")
                } header: {
                    Text("General")
                        .accessibilityAddTraits(.isHeader)
                }

                Section {
                    AccessibleLabeledSlider(
                        label: "Object & Mesh Detail (LOD Factor)",
                        value: $lodFactorDraft,
                        range: WorldRenderOptimization.minLodFactor...WorldRenderOptimization.maxLodFactor,
                        unit: .multiplier,
                        step: 0.05,
                        summary: "Matches RenderVolumeLODFactor (0.5x–4.0x). Higher keeps distant mesh detail; lower boosts FPS. This is the trunk render-settings LOD (default 1.25x), not the LOD sheet's viewer default (1.0x) — the renderer leg reconciles the two (O116.1).",
                        onEditingChanged: { editing in
                            if !editing {
                                var updated = prefs
                                updated.lodFactor = WorldRenderOptimization.clampLodFactor(lodFactorDraft)
                                commit(updated)
                            }
                        }
                    )
                    .accessibilityIdentifier("settings_lod_factor_slider")
                    AccessibleSwitchRow(
                        title: "Haptic feedback",
                        isOn: Binding(
                            get: { prefs.hapticFeedbackEnabled },
                            set: { next in
                                var updated = prefs
                                updated.hapticFeedbackEnabled = next
                                commit(updated)
                            }
                        ),
                        summary: "Controls tactile haptic feedback across Linkpoint controls, HUD chips, appearance pickers, and the virtual movement joystick."
                    )
                    .accessibilityIdentifier("settings_haptic_feedback_toggle")
                    AccessibleSwitchRow(
                        title: "Progressive Avatar Load-In",
                        isOn: Binding(
                            get: { prefs.auroraProgressiveAvatarStreaming },
                            set: { next in
                                var updated = prefs
                                updated.auroraProgressiveAvatarStreaming = next
                                commit(updated)
                            }
                        ),
                        summary: "Streams your avatar, nearby residents, and worn attachments ahead of world scenery."
                    )
                    .accessibilityIdentifier("settings_progressive_avatar_toggle")
                } header: {
                    Text("Mesh & Avatars")
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    Text("Shadow detail, glow, VRAM budget, avatar complexity, shadow scale, and dynamic sky live in their existing iOS stores or arrive with the renderer leg — they are not re-created here (O116.2).")
                        .linkpointFont(.footnote)
                }

                Section {
                    AccessibleSwitchRow(
                        title: "Sun & Moon God Rays",
                        isOn: Binding(
                            get: { prefs.auroraGodRaysEnabled },
                            set: { next in
                                var updated = prefs
                                updated.auroraGodRaysEnabled = next
                                commit(updated)
                            }
                        ),
                        summary: "Crepuscular radial light shafts around the sun and moon in Filament on Metal."
                    )
                    .accessibilityIdentifier("settings_god_rays_toggle")
                    if prefs.auroraGodRaysEnabled {
                        AccessibleLabeledSlider(
                            label: "God-Ray Intensity",
                            value: $godRaysIntensityDraft,
                            range: 0...1,
                            unit: .percent,
                            step: 0.01,
                            onEditingChanged: { editing in
                                if !editing {
                                    var updated = prefs
                                    updated.auroraGodRaysIntensity = godRaysIntensityDraft
                                    commit(updated)
                                }
                            }
                        )
                        .accessibilityIdentifier("settings_god_rays_intensity")
                    }
                    AccessibleSwitchRow(
                        title: "Night & Twilight Sky Aurora",
                        isOn: Binding(
                            get: { prefs.auroraSkyEnabled },
                            set: { next in
                                var updated = prefs
                                updated.auroraSkyEnabled = next
                                commit(updated)
                            }
                        ),
                        summary: "Animated northern lights curtains across night and twilight skies."
                    )
                    .accessibilityIdentifier("settings_sky_aurora_toggle")
                    if prefs.auroraSkyEnabled {
                        AccessibleLabeledSlider(
                            label: "Sky Aurora Intensity",
                            value: $skyAuroraIntensityDraft,
                            range: 0...1,
                            unit: .percent,
                            step: 0.01,
                            onEditingChanged: { editing in
                                if !editing {
                                    var updated = prefs
                                    updated.auroraSkyIntensity = skyAuroraIntensityDraft
                                    commit(updated)
                                }
                            }
                        )
                        .accessibilityIdentifier("settings_sky_aurora_intensity")
                    }
                    AccessibleLabeledSlider(
                        label: "Atmospheric Fog Density",
                        value: $fogDensityDraft,
                        range: 0...2,
                        unit: .multiplier,
                        step: 0.01,
                        summary: "Scales height-aware atmospheric haze and directional sun inscatter.",
                        onEditingChanged: { editing in
                            if !editing {
                                var updated = prefs
                                updated.auroraFogDensityMultiplier = fogDensityDraft
                                commit(updated)
                            }
                        }
                    )
                    .accessibilityIdentifier("settings_fog_density_slider")
                    AccessibleLabeledSlider(
                        label: "Bloom Glow Strength",
                        value: $bloomStrengthDraft,
                        range: 0...1.5,
                        unit: .multiplier,
                        step: 0.01,
                        summary: bridge.glowOn
                            ? "Adjusts bloom intensity in Filament on Metal."
                            : "Enable Glow / Bloom above to apply bloom strength.",
                        enabled: bridge.glowOn,
                        onEditingChanged: { editing in
                            if !editing {
                                var updated = prefs
                                updated.auroraBloomStrength = bloomStrengthDraft
                                commit(updated)
                            }
                        }
                    )
                    .accessibilityIdentifier("settings_bloom_strength_slider")
                } header: {
                    Text("Aurora Atmosphere & Shaders")
                        .accessibilityAddTraits(.isHeader)
                } footer: {
                    Text("Mirror cycle 181 (Android c6c98df0). The Metal world view does not exist yet, so these settings persist and the renderer leg applies them (O116.5). Force Sky Aurora Preview lives in the PhotoTools drawer on Android, not here — it rides that drawer's iOS landing (O181-2).")
                        .linkpointFont(.footnote)
                }

                Button("Reset Graphics to Recommended (Mid)") {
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
                qualityLevelDraft = Float(WorldRenderOptimization.nearestPresetLevel(
                    prefs.snapshot(shadowDetail: bridge.shadowDetail, glowOn: bridge.glowOn)))
                drawDistanceDraft = prefs.drawDistanceMeters
                maxObjectsDraft = Float(prefs.maxDrawnObjects)
                lodFactorDraft = prefs.lodFactor
                godRaysIntensityDraft = prefs.auroraGodRaysIntensity
                skyAuroraIntensityDraft = prefs.auroraSkyIntensity
                fogDensityDraft = prefs.auroraFogDensityMultiplier
                bloomStrengthDraft = prefs.auroraBloomStrength
            }
            .alert("Save Graphics Preset", isPresented: $showSavePresetDialog) {
                TextField("Preset name (e.g. Clubbing, Photo)", text: $newPresetName)
                Button("Save") {
                    let name = SavedGraphicsPresetCodec.sanitizeName(newPresetName)
                    guard !name.isEmpty else { return }
                    var updated = prefs
                    updated.savedPresets.removeAll { $0.name.lowercased() == name.lowercased() }
                    updated.savedPresets.append(SavedGraphicsPreset(name: name, snapshot: snapshot))
                    commit(updated)
                    showSavePresetDialog = false
                }
                .accessibilityIdentifier("settings_save_preset_confirm")
                Button("Cancel", role: .cancel) {
                    showSavePresetDialog = false
                }
                .accessibilityIdentifier("settings_save_preset_cancel")
            } message: {
                Text("Store your current Draw Distance, LOD, Shadows, Glow, Sky, VRAM, and ARC as a reusable preset.")
            }
        }
    }
}

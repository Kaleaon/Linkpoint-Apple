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
    @State private var prefs: GraphicsRenderPreferences = .default
    @State private var showSavePresetDialog = false
    @State private var newPresetName = ""
    @State private var showLodDebugDisclosure = false
    @State private var showMotionSmoothingDisclosure = false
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
        drawDistanceDraft = Double(prefs.drawDistanceMeters)
        maxObjectsDraft = Double(prefs.maxDrawnObjects)
        lodFactorDraft = Double(prefs.lodFactor)
        godRaysIntensityDraft = Double(prefs.auroraGodRaysIntensity)
        skyAuroraIntensityDraft = Double(prefs.auroraSkyIntensity)
        fogDensityDraft = Double(prefs.auroraFogDensityMultiplier)
        bloomStrengthDraft = Double(prefs.auroraBloomStrength)
        qualityLevelDraft = Double(WorldRenderOptimization.nearestPresetLevel(snapshot))
        renderingSettingsStore.updateGraphicsRenderPreferences(prefs)
    }

    var body: some View {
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
                            renderingSettingsStore.setRenderBackend(next)
                        }
                    )) {
                        ForEach(RenderBackend.allCases, id: \.self) { backend in
                            Text(backend.label)
                                .tag(backend)
                                .accessibilityIdentifier("settings_render_engine_\(backend.key)")
                        }
                    }
                    .pickerStyle(.inline)
                    .accessibilityLabel("3D render engine")
                    Text(renderingSettingsStore.renderBackendStatus.statusLine)
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("settings_render_engine_status")
                    if renderingSettingsStore.renderBackendStatus.fallbackOccurred,
                       let reason = renderingSettingsStore.renderBackendStatus.fallbackReason {
                        Text(reason)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("3D Render Engine")
                } footer: {
                    Text("The Metal world view does not exist yet, so the choice persists and the renderer leg applies it (O116.5). Changing the engine tears the world view down and remounts it — no relog.")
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
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("V-Sync & Frame Pacing")
                            .linkpointFont(.headline)
                            .linkpointHeading(.h3)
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
                    }
                } header: {
                    Text("Power Efficiency & Adaptive V-Sync")
                } footer: {
                    Text("Battery Saver caps the frame rate at 30 FPS and forces 50%–72% render scale in every V-Sync mode. Low Power Mode and thermal state are read from iOS, not invented.")
                }

                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Performance vs. Quality")
                            Spacer()
                            Text(exactPreset?.label ?? "Custom (\(GraphicsPreset.byLevel(sliderLevel).label))")
                                .linkpointFont(.body, monospacedDigit: true)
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
                                    renderingSettingsStore.noteUserPreset(picked)
                                    qualityLevelDraft = Double(sliderLevel)
                                }
                            }
                        )
                        .accessibilityLabel("Graphics quality")
                        .accessibilityIdentifier("settings_graphics_quality_slider")
                        Text(exactPreset?.summary ?? "Custom settings — move slider or pick a tier to apply a standard Second Life quality profile.")
                            .linkpointFont(.footnote)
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
                                    renderingSettingsStore.noteUserPreset(preset)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .tint(exactPreset == preset ? .accentColor : nil)
                                .accessibilityIdentifier("settings_graphics_preset_\(preset.key)")
                            }
                        }
                    }
                } header: {
                    Text("Quality and Speed (Low to Ultra)")
                } footer: {
                    Text("\(statusLabel) · \(Int(prefs.drawDistanceMeters))m draw · \(prefs.maxDrawnObjects) objs · \(String(format: "%.2fx", prefs.lodFactor)) LOD\(prefs.batterySaverEnabled ? " · Battery Saver (30 FPS)" : "")")
                }

                Section {
                    Toggle("Adaptive quality", isOn: Binding(
                        get: { prefs.adaptiveQualityEnabled },
                        set: { next in
                            var updated = prefs
                            updated.adaptiveQualityEnabled = next
                            commit(updated)
                        }
                    ))
                    .accessibilityIdentifier("settings_adaptive_quality_toggle")
                    Text(prefs.adaptiveQualityEnabled
                        ? "\(renderingSettingsStore.adaptiveQualityStatus). Steps the quality preset down on sustained low FPS (below 24) and back up on sustained headroom (above 55) — never above the preset you chose. The Metal world view does not exist yet, so no frame-rate samples arrive and the level stays at your preset until the renderer leg wires the feed."
                        : "Off — your quality preset is never changed automatically. Turn it on to let the viewer step the preset down on sustained low FPS (below 24) and back up on sustained headroom (above 55), never above the preset you chose.")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("settings_adaptive_quality_summary")
                } header: {
                    Text("Adaptive Quality (DeltaFPS)")
                } footer: {
                    Text("Mirroring linkpoint-pc be19cf5b slice 5. A step needs 6 low samples to drop (about 3 s at ~2 samples/sec), 20 high samples to restore, and a 10-sample cooldown after every change — a single busy frame never flaps the settings.")
                }

                Section {
                    HStack {
                        Text("Saved Graphics Presets (\(prefs.savedPresets.count)/\(SavedGraphicsPresetCodec.maxSavedPresets))")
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
                }

                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Draw Distance")
                            Spacer()
                            Text("\(Int(drawDistanceDraft)) m")
                                .linkpointFont(.body, monospacedDigit: true)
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
                        .accessibilityLabel("Draw distance")
                        .accessibilityIdentifier("settings_draw_distance_slider")
                        Text("Visibility horizon for prims, meshes, and residents (32m–512m, SL standard, default 128m). Distance cull only — frustum culling is a later chunk. Draw distance removes objects; LOD factor degrades them.")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Max Rendered Objects")
                            Spacer()
                            Text("\(Int(maxObjectsDraft))")
                                .linkpointFont(.body, monospacedDigit: true)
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
                        Text("Caps simultaneous visible objects closest to the camera to prevent CPU/GPU stalls.")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Toggle("Dynamic resolution scaling", isOn: Binding(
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
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                    Toggle("Predictive Texture Preloading", isOn: Binding(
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
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("General")
                }

                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Object & Mesh Detail (LOD Factor)")
                            Spacer()
                            Text(String(format: "%.2fx", lodFactorDraft))
                                .linkpointFont(.body, monospacedDigit: true)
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
                        Text("Matches RenderVolumeLODFactor (0.5x–4.0x, default 1.25x). Higher keeps distant mesh detail; lower boosts FPS. Cap 4.0 is a Linkpoint choice — the viewer's upper clamp is unpinned.")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Avatar LOD factor")
                            Spacer()
                            Text(LodDebugFormat.lodFactorText(LodPreferences.defaultAvatarLodFactor))
                                .linkpointFont(.body, monospacedDigit: true)
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: .constant(Double(LodPreferences.defaultAvatarLodFactor)), in: 0.01...4.0)
                            .disabled(true)
                            .accessibilityLabel("Avatar L O D factor, disabled")
                        Text("Avatar LOD is not modelled yet — no avatar LOD resolver exists (design §6).")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Toggle("Haptic feedback", isOn: Binding(
                        get: { prefs.hapticFeedbackEnabled },
                        set: { next in
                            var updated = prefs
                            updated.hapticFeedbackEnabled = next
                            commit(updated)
                        }
                    ))
                    .accessibilityLabel("Haptic feedback")
                    .accessibilityIdentifier("settings_haptic_feedback_toggle")
                    Text("Controls tactile haptic feedback across Linkpoint controls, HUD chips, appearance pickers, and the virtual movement joystick.")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                    Toggle("Progressive Avatar Load-In", isOn: Binding(
                        get: { prefs.auroraProgressiveAvatarStreaming },
                        set: { next in
                            var updated = prefs
                            updated.auroraProgressiveAvatarStreaming = next
                            commit(updated)
                        }
                    ))
                    .accessibilityIdentifier("settings_progressive_avatar_toggle")
                    Text("Streams your avatar, nearby residents, and worn attachments ahead of world scenery.")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("Mesh & Avatars")
                } footer: {
                    Text("VRAM budget, avatar complexity, shadow scale, and dynamic sky arrive with the renderer leg — they are not re-created here (O116.2).")
                }

                Section {
                    Picker("Shadow detail", selection: Binding(
                        get: { renderingSettingsStore.shadowDetail },
                        set: { renderingSettingsStore.setShadowDetail($0) }
                    )) {
                        ForEach(shadowDetailLevels, id: \.value) { level in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(level.label)
                                Text(level.note)
                                    .linkpointFont(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                            .tag(level.value)
                        }
                    }
                    .pickerStyle(.inline)
                    .accessibilityLabel("Shadow detail")
                    .accessibilityIdentifier("settings_shadow_detail_picker")
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Spot shadow maps in use")
                            .linkpointFont(.headline)
                            .linkpointHeading(.h3)
                        Text("\(renderingSettingsStore.spotShadowWinners.count) of \(maxSpotShadows) — the ≤ 2 winning spots by projected pixel area, gated on shadow detail ≥ 2. The count is the sync's winner set; no Filament shadow map exists yet, because there is no 3D view to apply the castShadows the sync issues — spot shadows arrive with the 3D view (M3).")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                        Text("Slot changes snap — the viewer's PROJECTOR_SHADOW_FADE cross-fade has no Filament analogue. LightFade still fades the light's intensity; only the shadow appears or disappears with the slot.")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Lighting & Shadows")
                } footer: {
                    if let options = renderingSettingsStore.sunShadowOptions {
                        Text("The viewer's RenderShadowDetail — 0 None, 1 Sun/Moon, 2 Sun/Moon + Projectors. Sun shadows \(renderingSettingsStore.sunShadowsActive ? "on" : "off") — 4-split map \(options.mapSize)×\(options.mapSize), fractions \(options.splitFractions.map { String(format: "%.3f", $0) }.joined(separator: ", ")). The environment dome (sky / water / clouds / stars) never casts or receives.")
                    } else {
                        Text("The viewer's RenderShadowDetail — 0 None, 1 Sun/Moon, 2 Sun/Moon + Projectors. Sun shadows apply at the next environment sync — the 4-split map is resolved there. The environment dome (sky / water / clouds / stars) never casts or receives.")
                    }
                }

                Section {
                    Toggle("Sun & Moon God Rays", isOn: Binding(
                        get: { prefs.auroraGodRaysEnabled },
                        set: { next in
                            var updated = prefs
                            updated.auroraGodRaysEnabled = next
                            commit(updated)
                        }
                    ))
                    .accessibilityIdentifier("settings_god_rays_toggle")
                    Text("Crepuscular radial light shafts around the sun and moon in Filament on Metal.")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                    if prefs.auroraGodRaysEnabled {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("God-Ray Intensity")
                                Spacer()
                                Text("\(Int(godRaysIntensityDraft * 100))%")
                                    .linkpointFont(.body, monospacedDigit: true)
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
                    Toggle("Night & Twilight Sky Aurora", isOn: Binding(
                        get: { prefs.auroraSkyEnabled },
                        set: { next in
                            var updated = prefs
                            updated.auroraSkyEnabled = next
                            commit(updated)
                        }
                    ))
                    .accessibilityIdentifier("settings_sky_aurora_toggle")
                    Text("Animated northern lights curtains across night and twilight skies.")
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                    if prefs.auroraSkyEnabled {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("Sky Aurora Intensity")
                                Spacer()
                                Text("\(Int(skyAuroraIntensityDraft * 100))%")
                                    .linkpointFont(.body, monospacedDigit: true)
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
                            Text("Atmospheric Fog Density")
                            Spacer()
                            Text(String(format: "%.2fx", fogDensityDraft))
                                .linkpointFont(.body, monospacedDigit: true)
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
                        Text("Scales height-aware atmospheric haze and directional sun inscatter.")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle(isOn: Binding(
                            get: { renderingSettingsStore.glowOn },
                            set: { renderingSettingsStore.setGlowOn($0) }
                        )) {
                            VStack(alignment: .leading) {
                                Text("Glow / Bloom")
                                Text(
                                    renderingSettingsStore.glowOn
                                        ? "Glowing faces bloom — bright faces soften into the scene"
                                        : "Off — no bloom post-processing"
                                )
                                .linkpointFont(.caption)
                                .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityIdentifier("settings_glow_toggle")
                        Text("Bloom fires on any pixel brighter than 1.0 — in practice, glowing faces. The viewer's own glow pass is alpha-driven; Filament has no equivalent, so the threshold is the selection mechanism.")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Bloom Glow Strength")
                            Spacer()
                            Text(String(format: "%.2fx", bloomStrengthDraft))
                                .linkpointFont(.body, monospacedDigit: true)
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
                        .disabled(!renderingSettingsStore.glowOn)
                        .accessibilityLabel("Bloom glow strength")
                        .accessibilityIdentifier("settings_bloom_strength_slider")
                        Text(renderingSettingsStore.glowOn
                            ? "Adjusts bloom intensity in Filament on Metal."
                            : "Enable Glow / Bloom above to apply bloom strength.")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("Aurora Atmosphere & Shaders")
                } footer: {
                    Text("Mirror cycle 181 (Android c6c98df0). The Metal world view does not exist yet, so these settings persist and the renderer leg applies them (O116.5). Force Sky Aurora Preview lives in the PhotoTools drawer on Android, not here — it rides that drawer's iOS landing (O181-2).")
                }

                Section {
                    DisclosureGroup("LOD Debug Overlay", isExpanded: $showLodDebugDisclosure) {
                        Toggle("Show LOD debug", isOn: Binding(
                            get: { renderingSettingsStore.showLodDebug },
                            set: { renderingSettingsStore.setShowLodDebug($0) }
                        ))
                        .accessibilityLabel("Show L O D debug overlay")
                        .accessibilityIdentifier("settings_lod_debug_toggle")
                        Text("A debug overlay, not a default HUD element. Telemetry verbosity does not toggle it — the two are independent.")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                        if renderingSettingsStore.showLodDebug {
                            LodDebugOverlayView()
                            Text("The overlay is shown here until the Filament world view lands — it is not attached to a live 3D view yet.")
                                .linkpointFont(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .accessibilityIdentifier("settings_lod_debug_disclosure")

                    DisclosureGroup("Motion Smoothing (M2 — Coming with 3D View)", isExpanded: $showMotionSmoothingDisclosure) {
                        motionSmoothingRows
                    }
                    .accessibilityIdentifier("settings_motion_smoothing_disclosure")
                } header: {
                    Text("Advanced & Debug")
                }

                Button("Reset Graphics to Recommended (Mid)") {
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
                prefs = renderingSettingsStore.graphicsRenderPreferences
                qualityLevelDraft = Double(WorldRenderOptimization.nearestPresetLevel(
                    prefs.snapshot(shadowDetail: renderingSettingsStore.shadowDetail, glowOn: renderingSettingsStore.glowOn)))
                drawDistanceDraft = Double(prefs.drawDistanceMeters)
                maxObjectsDraft = Double(prefs.maxDrawnObjects)
                lodFactorDraft = Double(prefs.lodFactor)
                godRaysIntensityDraft = Double(prefs.auroraGodRaysIntensity)
                skyAuroraIntensityDraft = Double(prefs.auroraSkyIntensity)
                fogDensityDraft = Double(prefs.auroraFogDensityMultiplier)
                bloomStrengthDraft = Double(prefs.auroraBloomStrength)
            }
            .onChange(of: renderingSettingsStore.shadowDetail) { _, _ in
                qualityLevelDraft = Double(sliderLevel)
            }
            .onChange(of: renderingSettingsStore.glowOn) { _, _ in
                qualityLevelDraft = Double(sliderLevel)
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
            .linkpointSheetChrome(
                title: "Graphics & Quality",
                embeddedInNavigationStack: embeddedInNavigationStack
            )
    }

    @ViewBuilder
    private var motionSmoothingRows: some View {
        let motion = MotionInterpolationSettings.default
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Velocity interpolate", isOn: .constant(motion.velocityInterpolate))
                .disabled(true)
                .accessibilityLabel("Velocity interpolate, disabled")
            Text(MotionInterpolation.velocityInterpolateHelpLine)
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
        }
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Ping interpolate", isOn: .constant(motion.pingInterpolate))
                .disabled(true)
                .accessibilityLabel("Ping interpolate, disabled")
            Text("Advances a freshly received position along its velocity by ping delay. Off by default — the viewer never enables it silently.")
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
        }
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Interpolation time")
                Spacer()
                Text("\(MotionInterpolation.jsonNumber(motion.interpolationTime)) s")
                    .linkpointFont(.body, monospacedDigit: true)
                    .accessibilityLabel("Interpolation time \(MotionInterpolation.jsonNumber(motion.interpolationTime)) seconds")
            }
            Stepper(
                "",
                value: .constant(motion.interpolationTime),
                in: 0...Double.greatestFiniteMagnitude,
                step: 0.1
            )
            .disabled(true)
            .accessibilityLabel("Interpolation time, disabled")
            Text("How long to extrapolate object motion after the last packet. Extrapolation tapers from 1 s and stops at 3 s — the intended mapping, not the shipped viewers' crossed one.")
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
        }
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Interpolation phase out")
                Spacer()
                Text("\(MotionInterpolation.jsonNumber(motion.phaseOut)) s")
                    .linkpointFont(.body, monospacedDigit: true)
                    .accessibilityLabel("Interpolation phase out \(MotionInterpolation.jsonNumber(motion.phaseOut)) seconds")
            }
            Stepper(
                "",
                value: .constant(motion.phaseOut),
                in: 0...Double.greatestFiniteMagnitude,
                step: 0.1
            )
            .disabled(true)
            .accessibilityLabel("Interpolation phase out, disabled")
            Text("Seconds to phase out interpolated motion. The taper curve between 1 s and 3 s is pinned by the core claim, not by this view.")
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
        }
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Region crossing interpolation time")
                Spacer()
                Text("\(MotionInterpolation.jsonNumber(motion.regionCrossingTime)) s")
                    .linkpointFont(.body, monospacedDigit: true)
                    .accessibilityLabel("Region crossing interpolation time \(MotionInterpolation.jsonNumber(motion.regionCrossingTime)) seconds")
            }
            Stepper(
                "",
                value: .constant(motion.regionCrossingTime),
                in: 0...Double.greatestFiniteMagnitude,
                step: 0.1
            )
            .disabled(true)
            .accessibilityLabel("Region crossing interpolation time, disabled")
            Text("How long to extrapolate object motion after crossing regions — never longer than this, even if the interpolation time would allow more.")
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
        }
        VStack(alignment: .leading, spacing: 4) {
            Text("\(MotionInterpolation.m2HonestLine) The five rows show the shipped defaults as display values only — nothing here is saved, and no settings file is written. Capability `\(MotionInterpolation.capabilityKey)`: \(renderingSettingsStore.motionInterpolationAvailable ? "available" : "not available").")
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
            Text("Tick state: \(renderingSettingsStore.motionTickStateLabel)")
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
            Text("Own avatar is never predicted — it moves only on the simulator's echo. Forward extrapolation only, no snapshot buffer, no render delay.")
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

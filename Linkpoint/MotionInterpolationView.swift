// Linkpoint for iOS — Settings MOTION SMOOTHING sub-section (U-68, mirror cycle 23).
//
// The Settings · 4030 GRAPHICS MOTION SMOOTHING sub-section from
// the Windows session-179 spec (`u68-motion-interpolation-spec.md`,
// §§2/4), translated into iOS parameters (never a copy of WinUI 3):
// the five interpolation settings under their viewer names, in a
// sheet from the connected view — the same sheet-per-section pattern
// as Camera / Text Mode / LOD / Voice moderation / Privacy, because
// there is no unified Settings screen in the iOS shell yet
// (session 361 F361.10). SwiftUI Toggle / Stepper, no UIKit; the
// sheet dismisses by swipe-down, which discards nothing — there is
// no draft, because nothing is staged to save.
//
// M2 SHIP SHAPE — visible, disabled, honest (spec §4, D-U68-4):
// all five rows are VISIBLE and DISABLED, with the honest line
// "Motion smoothing arrives with the 3D view (M3)." under the
// sub-section header. NO file is written in M2: the voice-processing
// precedent (D-VPS, session 174) governs — a disabled control that
// writes a settings file is a fake control, so the five rows show
// the shipped defaults (1 / 0 / 3 / 1 / 1) as display values only.
// The `MotionInterpolationStore` file shape exists for the M3
// milestone; this view never calls it. SAVE CHANGES never claims
// them saved — there is no save button here at all, and no staged
// draft: the button must never claim a disabled pref was saved
// (settings spec §2 rule). The sub-section lives in GRAPHICS
// (D-U68-3), below the six renderer rows — on iOS that means this
// sheet, until the unified Settings screen hosts it under its
// SETTINGS · 4030 heading.
//
// HONEST LINES (carried verbatim from the spec, not softened):
// - "Motion smoothing arrives with the 3D view (M3)."
// - "Turning this off also stops llTargetOmega wheels and
//   spinners." — the VelocityInterpolate toggle's help line.
// - The capabilities key `motion_interpolation` is `false` in M2
//   (spec §8, D-U68-5) — the section lives or dies as one core
//   chunk, so no per-setting keys are offered.
// - The frame tick is a seam, not a live call: one
//   `lp_motion_tick()` per rendered frame from the Filament render
//   loop (spec §5) — no Filament view exists yet, so the seam is
//   the call site the world view will drive; this view never
//   claims a tick is running.
// - The Diagnostics TIME DILATION KPI card is a pointer only
//   (spec §7) — NOT this chunk's to wire; it shows "—" before the
//   first SimStats arrival.

import SwiftUI

/// Settings → GRAPHICS → MOTION SMOOTHING sub-section
/// (SETTINGS · 4030, U-68). M2: visible but disabled — the five
/// rows show the shipped defaults as display values only, and no
/// file is written. When the U-68 milestone lands, the section
/// becomes live: the rows bind to `bridge.motionSettings`, edits
/// persist per account (`MotionInterpolationStore`) and push to
/// the core once per login.
struct MotionInterpolationView: View {
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore

    /// The display values: the shipped defaults, always — in M2
    /// there is no stored value to read, and no edit to stage.
    private var settings: MotionInterpolationSettings {
        MotionInterpolationSettings.default
    }

    var body: some View {
        Form {
                Section {
                    // VelocityInterpolate — Toggle, default ON (1).
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("Velocity interpolate", isOn: .constant(settings.velocityInterpolate))
                            .disabled(true)
                            .accessibilityLabel("Velocity interpolate, disabled")
                        Text(MotionInterpolation.velocityInterpolateHelpLine)
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    // PingInterpolate — Toggle, default OFF (0).
                    VStack(alignment: .leading, spacing: 4) {
                        Toggle("Ping interpolate", isOn: .constant(settings.pingInterpolate))
                            .disabled(true)
                            .accessibilityLabel("Ping interpolate, disabled")
                        Text("Advances a freshly received position along its velocity by ping delay. Off by default — the viewer never enables it silently.")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    // InterpolationTime — Stepper, seconds, 1 decimal,
                    // default 3.
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Interpolation time")
                            Spacer()
                            Text("\(MotionInterpolation.jsonNumber(settings.interpolationTime)) s")
                                .linkpointFont(.body, monospacedDigit: true)
                                .accessibilityLabel("Interpolation time \(MotionInterpolation.jsonNumber(settings.interpolationTime)) seconds")
                        }
                        Stepper(
                            "",
                            value: .constant(settings.interpolationTime),
                            in: 0...Double.greatestFiniteMagnitude,
                            step: 0.1
                        )
                        .disabled(true)
                        .accessibilityLabel("Interpolation time, disabled")
                        Text("How long to extrapolate object motion after the last packet. Extrapolation tapers from 1 s and stops at 3 s — the intended mapping, not the shipped viewers' crossed one.")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    // InterpolationPhaseOut — Stepper, seconds,
                    // 1 decimal, default 1.
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Interpolation phase out")
                            Spacer()
                            Text("\(MotionInterpolation.jsonNumber(settings.phaseOut)) s")
                                .linkpointFont(.body, monospacedDigit: true)
                                .accessibilityLabel("Interpolation phase out \(MotionInterpolation.jsonNumber(settings.phaseOut)) seconds")
                        }
                        Stepper(
                            "",
                            value: .constant(settings.phaseOut),
                            in: 0...Double.greatestFiniteMagnitude,
                            step: 0.1
                        )
                        .disabled(true)
                        .accessibilityLabel("Interpolation phase out, disabled")
                        Text("Seconds to phase out interpolated motion. The taper curve between 1 s and 3 s is pinned by the core claim, not by this view.")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    // RegionCrossingInterpolationTime — Stepper,
                    // seconds, 1 decimal, default 1.
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("Region crossing interpolation time")
                            Spacer()
                            Text("\(MotionInterpolation.jsonNumber(settings.regionCrossingTime)) s")
                                .linkpointFont(.body, monospacedDigit: true)
                                .accessibilityLabel("Region crossing interpolation time \(MotionInterpolation.jsonNumber(settings.regionCrossingTime)) seconds")
                        }
                        Stepper(
                            "",
                            value: .constant(settings.regionCrossingTime),
                            in: 0...Double.greatestFiniteMagnitude,
                            step: 0.1
                        )
                        .disabled(true)
                        .accessibilityLabel("Region crossing interpolation time, disabled")
                        Text("How long to extrapolate object motion after crossing regions — never longer than this, even if the interpolation time would allow more.")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("MOTION SMOOTHING")
                } footer: {
                    Text("\(MotionInterpolation.m2HonestLine) The five rows show the shipped defaults as display values only — nothing here is saved, and no settings file is written. Capability `\(MotionInterpolation.capabilityKey)`: \(renderingSettingsStore.motionInterpolationAvailable ? "available" : "not available").")
                }
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Frame tick")
                            .linkpointFont(.headline)
                            .linkpointHeading(.h3)
                        Text("One motion tick per rendered frame, from the Filament render loop — the tick takes no time argument; the core owns the clock. No 3D view exists yet, so no tick is running: this is the call site the world view will drive, not a live tick.")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                        Text("Tick state: \(renderingSettingsStore.motionTickStateLabel)")
                            .linkpointFont(.footnote)
                            .foregroundStyle(.secondary)
                    }
                } header: {
                    Text("RENDER LOOP")
                } footer: {
                    Text("Own avatar is never predicted — it moves only on the simulator's echo. Forward extrapolation only, no snapshot buffer, no render delay.")
                }
            }
            .linkpointFormSurface()
            .linkpointFont(.body)
            .linkpointSheetChrome(title: "Motion Smoothing")
    }
}

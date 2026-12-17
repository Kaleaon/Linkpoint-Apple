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
    @Environment(\.locale) private var locale
    @Environment(RenderingSettingsStore.self) private var renderingSettingsStore

    var body: some View {
        Form {
            Section {
                MotionSmoothingControlRows()
            } header: {
                Text(LocalizedStringKey("shell.motion.motion_smoothing"))
                    .accessibilityAddTraits(.isHeader)
            } footer: {
                Text(AppLocalization.string("motion.honest_line_note", locale: locale, placeholders: ["honest": MotionInterpolation.m2HonestLine, "capability": MotionInterpolation.capabilityKey, "state": AppLocalization.string(renderingSettingsStore.motionInterpolationAvailable ? "common.available" : "common.unavailable", locale: locale)]))
                    .linkpointFont(.footnote)
            }
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(LocalizedStringKey("shell.motion.frame_tick"))
                        .linkpointFont(.headline)
                        .linkpointHeading(.h3)
                    Text(LocalizedStringKey("shell.motion.one_motion_tick_per_rendered"))
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                    Text(AppLocalization.string("motion.tick_state_value", locale: locale, placeholders: ["state": renderingSettingsStore.motionTickStateLabel]))
                        .linkpointFont(.footnote)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text(LocalizedStringKey("shell.motion.render_loop"))
                    .accessibilityAddTraits(.isHeader)
            } footer: {
                Text(LocalizedStringKey("shell.motion.own_avatar_is_never_predicted"))
                    .linkpointFont(.footnote)
            }
        }
        .linkpointFormSurface()
        .linkpointFont(.body)
        .linkpointSheetChrome(title: L10n.Shell.Motion.motionSmoothing)
    }
}

/// Shared disabled M2 motion-smoothing control rows used by both
/// `MotionInterpolationView` and `GraphicsSettingsView`.
struct MotionSmoothingControlRows: View {
    @Environment(\.locale) private var locale
    /// The display values: the shipped defaults, always — in M2
    /// there is no stored value to read, and no edit to stage.
    private var settings: MotionInterpolationSettings {
        MotionInterpolationSettings.default
    }

    var body: some View {
        // VelocityInterpolate — Toggle, default ON (1).
        AccessibleSwitchRow(
            title: L10n.Shell.Motion.velocityInterpolate.localized(in: locale),
            isOn: .constant(settings.velocityInterpolate),
            summary: MotionInterpolation.velocityInterpolateHelpLine,
            enabled: false,
            accessibilityLabelOverride: "Velocity interpolate, disabled"
        )
        // PingInterpolate — Toggle, default OFF (0).
        AccessibleSwitchRow(
            title: L10n.Shell.Motion.pingInterpolate.localized(in: locale),
            isOn: .constant(settings.pingInterpolate),
            summary: L10n.Shell.Motion.advancesAFreshlyReceivedPosition.localized(in: locale),
            enabled: false,
            accessibilityLabelOverride: "Ping interpolate, disabled"
        )
        // InterpolationTime — Stepper, seconds, 1 decimal,
        // default 3.
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(L10n.Shell.Motion.interpolationTime.key)
                Spacer()
                Text("\(MotionInterpolation.jsonNumber(settings.interpolationTime)) s")
                    .linkpointFont(.body, monospacedDigit: true)
                    .accessibilityLabel(L10n.Shell.Ui.interpolationTimeSeconds.formatted(in: locale, ["v1": "\(MotionInterpolation.jsonNumber(settings.interpolationTime))"]))
            }
            Stepper(
                "",
                value: .constant(settings.interpolationTime),
                in: 0 ... Double.greatestFiniteMagnitude,
                step: 0.1
            )
            .disabled(true)
            .accessibilityLabel(L10n.Shell.Ui.interpolationTimeDisabled.key)
            Text(LocalizedStringKey("shell.motion.how_long_to_extrapolate_object_2"))
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
        }
        // InterpolationPhaseOut — Stepper, seconds,
        // 1 decimal, default 1.
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(LocalizedStringKey("shell.motion.interpolation_phase_out"))
                Spacer()
                Text("\(MotionInterpolation.jsonNumber(settings.phaseOut)) s")
                    .linkpointFont(.body, monospacedDigit: true)
                    .accessibilityLabel(L10n.Shell.Ui.interpolationPhaseOutSeconds.formatted(in: locale, ["v1": "\(MotionInterpolation.jsonNumber(settings.phaseOut))"]))
            }
            Stepper(
                "",
                value: .constant(settings.phaseOut),
                in: 0 ... Double.greatestFiniteMagnitude,
                step: 0.1
            )
            .disabled(true)
            .accessibilityLabel(L10n.Shell.Ui.interpolationPhaseOutDisabled.key)
            Text(LocalizedStringKey("shell.motion.seconds_to_phase_out_interpolated"))
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
        }
        // RegionCrossingInterpolationTime — Stepper,
        // seconds, 1 decimal, default 1.
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(LocalizedStringKey("shell.motion.region_crossing_interpolation_time"))
                Spacer()
                Text("\(MotionInterpolation.jsonNumber(settings.regionCrossingTime)) s")
                    .linkpointFont(.body, monospacedDigit: true)
                    .accessibilityLabel(L10n.Shell.Ui.regionCrossingInterpolationTimeSeconds.formatted(in: locale, ["v1": "\(MotionInterpolation.jsonNumber(settings.regionCrossingTime))"]))
            }
            Stepper(
                "",
                value: .constant(settings.regionCrossingTime),
                in: 0 ... Double.greatestFiniteMagnitude,
                step: 0.1
            )
            .disabled(true)
            .accessibilityLabel(L10n.Shell.Ui.regionCrossingInterpolationTimeDisabled.key)
            Text(LocalizedStringKey("shell.motion.how_long_to_extrapolate_object"))
                .linkpointFont(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}

# Session 1983 (iOS) — HUD overlay border alpha escalation

CI: 01429815 and 3b75e05a all completed/failure standing.
Android cc004fa1 unchanged since s1982 (compare ahead 0).
Queued contract taken: 3ccb4b4e, HUD overlay border alpha
escalation via composited contrast checks (now in
HudOverlayThemeColors.kt): recessed content floor 7.0 in
high contrast, recessed border target 4.5 HC / 3.15 standard
with opaque HC alpha, overlay border target 4.5 HC / 3.0
standard, opaque when glass off or HC, alpha raised in 0.05
steps until composited contrast over black/white scenes
meets the floor.

iOS audit at 01429815: no hudOverlayBorderColor /
hudRecessed / compositeOver / compositedContrastRatio /
hudOverlayBorderAlpha anywhere; ColorContrast had the HC
floor constants but no compositing helpers.

Landed: ColorContrast.compositeOver +
compositedContrastRatio, HudOverlayBorderPolicy
(backgrounds/content/border, recessed arm included) in
Theme.swift, XCTest testHudOverlayBorderAlphaEscalation1983.
Non-finite requested alpha neutralised to 0 before escalation
(iOS derivation; Android coerceIn leaves NaN behaviour to
Kotlin).

Catch-up: hosts must supply pack hudOverlayBorderAlpha /
surface tokens (not yet in iOS ResolvedLook) and apply the
resolved alpha; queued Android arms playlist HLS f8e0c37c,
region-transition ea360ba8, Zen ba2bfc4f, inspector
102a5a7f, sheet e0f244df, segmented/chip hosts, SeeAVs,
badge grouping, background-notification host, on-device.
Mac HUD-border seam owed at the gate, staged-only.
UNVERIFIED-ON-APPLE (no Xcode; balance/replica only).

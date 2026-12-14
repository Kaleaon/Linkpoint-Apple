# Mirror cycle 583 (iOS) — HUD overlay layout settings

Target: Android 764e98e0dbb5ac7a6b9874a4cdd124138e926502
(direct commit on c2e179b2, "feat(viewer): add HUD overlay
layout settings and padding configuration"), newest
substantive landing in 906752ac..764e98e0 (9 commits;
also #615/#637 PlanetRenderer). Unshipped: direct
v2.0.0.578-582 tag lookups 404. The same Android commit
also carries BoM layer manager, stream cleartext, chat
and voice-APM changes — queued as catch-ups, not folded
into this bounded chunk. Queued PR #619 login draft
remains queued behind it.

## Semantics mirrored

- Global HUD scale 0.50...1.75 (default 1, 0.05 slider
  steps, 24 steps) multiplying per-HUD scale.
- Horizontal/top/bottom edge padding 0...0.30 (0.02
  steps, 14 steps), presets none 0/0/0, compact
  .04/.06/.08, comfortable .08/.12/.16, safe_inset
  .14/.18/.22; preset preserves scale; custom badge
  when no preset matches within 0.006; reset to default.
- Normalization clamps and replaces non-finite values;
  percents rounded; 2D cockpit extra insets padding*80
  points (max 24).
- Worn-HUD anchor padding: edge anchors move inward,
  centre recentres by bottom-top, zero padding is the
  legacy anchor exactly; same padding for fit + picking.
- Identical global-layout update is a no-op: no
  persist, no revision bump. Persistence keys match
  Android: hud_global_scale, hud_padding_horizontal,
  hud_padding_top, hud_padding_bottom.

## iOS parameters / defects not copied

SwiftUI single window, touch first: extra insets add to
the safe area and never replace notch/Dynamic Island/
home-indicator clearance; 44 pt minimum targets and
Dynamic Type are independent of HUD scale; Reduce
Motion makes the preview static; renderer sync defers
while the scene is inactive (persist still happens).
NaN aspect/anchor hardening and preset-key trimming;
Android dp/TalkBack/Compose parameters not copied.
Prior credit: HudMeasuredSlotPolicy (measured slots,
safe-area clearance) and HudSlotCoordinatorPolicy —
this layer sits above them, no duplication. No macOS
code or settings.

## Verification

swift_balance ([],0) policy+tests via vectors.py
import; python replica PASS. UNVERIFIED-ON-APPLE
(no Xcode; Appetize owed).

## Catch-ups

- G-583-1 live wiring: UserDefaults persistence,
  SwiftUI controls (preset chips, sliders, preview,
  VoiceOver percents) in Quick Prefs / settings,
  cockpit insets in the world shell, Metal fit-matrix
  + touch pick-ray consuming anchorViewPosition and
  the global transform, revision-gated HUD sync.
- G-583-2 Xcode/Appetize verdict.
- Queued from the same Android commit/range: BoM layer
  manager, stream cleartext HTTPS upgrade, chat and
  voice-APM changes, #615/#637 PlanetRenderer, and
  PR #619 login draft/language a11y.

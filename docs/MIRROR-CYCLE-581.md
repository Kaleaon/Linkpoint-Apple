# Mirror cycle 581 (iOS) — progress track tokens + ThemedCard kits

Target: Android PR #640 (merge e63c6fe3, head 0219763a,
8 files +246/-95), newest substantive landing in
b576dba4..e63c6fe3 (range also carries #625 locale,
#590 planet yaw/pitch dt, #638 EGL resume, #639 parcel
media URL validation — queued behind this cycle).
Unshipped: merged 2026-12-14T17:27Z, v2.0.0.575 tag
lookup 404.

## Semantics mirrored

- trackShapeFor exact over cycle-544 CardStyle: flat
  rectangle; cap/tonal pill; chamfer max(corner,4);
  box/rule/quiet rectangle at 0 else rounded(corner);
  soft pill >=10 else rounded(max(corner,6)).
- Linear 6pt / stacked 16pt default to the token
  (explicit override allowed, system shapes not),
  border controlBorderWidth floored 1, segment min 3pt.
- ThemedCard kits: error container 0.28 / solid
  semantic banner containers, semantic border 0.45
  only when bordered (flat/cap/tonal borderless),
  default border off error/banner, accent
  error/offline, badge icon boxes, tile detail boxes,
  skeleton bars track shape, compact padding leading
  8/12 trailing 12 vertical 8, one-line ellipsis.

## iOS parameters / defects not copied

Touch 44pt, single window, safe areas, Dynamic Type,
VoiceOver, leading accent RTL. Pill radius height/2
not 999dp; radius clamp height/2; non-finite
sanitised; inflow/outflow same chrome; source-grep
tests not mirrored; cycle-578 stale kept (Android
diff has no STALE). No macOS code/settings. Prior
credit cycle 544 CardStyle/ThemedCard, 578 stale.

## Verification

swift_balance ([],0) policy+tests via vectors.py
import; python replica PASS. UNVERIFIED-ON-APPLE.

## Catch-ups

- G-581-1 live wiring: resolver exposes
  progressTrackShape; track/state/banner/destination/
  skeleton views consume policy; #625/#590/#638/#639
  queued.
- G-581-2 Xcode/Appetize verdict.

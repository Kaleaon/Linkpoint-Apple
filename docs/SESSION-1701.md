# Session 1701 (iOS) - controller hotspot state i18n

CI verdicts: a2431a4a (c867) and 82c4110e (s1700)
both Lint + Swift Lint + Appetize completed/failure
(the standing failure class; Appetize no longer
merely pending). Android 45ac1b21..164f0e30 (4) is
GLES software-ES gating + test-race fixes + merges:
no iOS contract (Metal renderer, no GLES path).

Took the queued Android 45ac1b21 slice: controller
hotspot state + stick deflection, 7 keys verbatim
x11 (settings_controller_mapping_state_pressed /
_pulled, settings_controller_stick_centered,
settings_controller_stick_deflection_down/left/
right/up; %1$d -> %1$lld). Typed
L10n.Shell.Gamepad mappingState*/stick* + allKeys.

GamepadHotspotStateLabels quantizes pull/deflection
to percent-10 exactly like Android
(quantizePercent10 / quantizeSignedPercent10,
NaN -> 0, clamped), composes Pressed / Pulled %
for diagram hotspots (L2/R2 read the live trigger
values), and renders centered / left-right-up-down
deflection under each stick card, where VoiceOver
can read what the puck offset only showed. The
not-pressed wording stays English (no Android key
for it) and is disclosed, not invented. Selected /
Bound / Unbound reuse pre-existing Android keys and
were not duplicated; iOS bound state already rides
the short-action label.

UNVERIFIED-ON-APPLE (no Xcode here).

# Session 1702 (iOS) - controller short-action i18n

CI verdicts: d42e1c77 (s1701) and a2431a4a (c867)
both Lint + Swift Lint + Appetize completed/failure
(the standing failure class). Android unchanged
164f0e30; Apple unchanged d42e1c77 at start.

Took the queued Android 01e768d2 slice: controller
short-action + stick role labels, 33 keys verbatim
x11 (28 settings_controller_action_short_*,
settings_controller_left_stick_move_strafe/_turn,
settings_controller_mapping_currently_owner,
settings_controller_right_stick_camera_rotate and
its _inverted template; %1$s -> %1$@). Typed
L10n.Shell.Gamepad actionShort*/leftStickMove*/
mappingCurrentlyOwner/rightStickCameraRotate* +
allKeys. Catalog 6014 -> 6047, pre-existing entries
unchanged.

GamepadShortActionLabels maps each iOS WorldAction
to its Android short-label key; diagram badges and
their accessibility labels now bind the in-app
locale, and the stick cards' role labels render the
localized left-stick summary and right-stick camera
rotate (inverted-axis letters X before Y, Android
order). Per-field degradation to the existing
English WorldInputConfig labels. Disclosed gaps:
iOS-only toggleHighlightTransparent/toggleBeacons
have no Android short key and keep English;
Android-only primary-fire/release-controls/
sit-on-ground/master-mute keys are catalog parity
only (no iOS action); unbound reuses the existing
shell.gamepad.unbound; Left/Right Stick card titles
and the currently-owner picker wording have no iOS
surface yet and were not invented.

UNVERIFIED-ON-APPLE (no Xcode here).

# Session 1535 — WorldMovementPad verbatim labels localized

CI verdicts at audit: e5c9e55c (1534) Lint FAILURE
(policy-reachability ratchet: s1534 wired
alwaysRunRestrictedNotice, so its baseline entry went
stale and the ceiling drops 1878 -> 1877; fixed here),
Swift/Appetize pending; 113df7ea (1533) Lint SUCCESS,
Swift/Appetize cancelled (superseded). Localization
lint itself passed on e5c9e55c.

Gap: the movement pad's accessibility surface was
verbatim English while its Run label/hint already used
catalog keys — Forward / Turn Left / Turn Right /
Strafe Left / Back / Strafe Right button labels, the
default pad-button hint, the Run on/off announcement,
the On/Off accessibility value, and the Switch to
D-Pad / Switch to Touch Joystick corner-toggle label.

Fix, reusing exact-English catalog entries where they
exist: Forward/Back via common.forward/common.back
(forward gains its typed constant + allKeys entry),
Turn/Strafe via typed.world_action.*, On/Off via
shell.world_controls.on/off. Five new
shell.world_controls keys (pad_button_hint, run_on,
run_off, switch_to_d_pad, switch_to_touch_joystick)
in all 11 locales, machine-quality, no passthroughs;
catalog 4615 -> 4620, pre-existing entries
parse-unchanged. Typed constants + allKeys. The pad,
DPad column and pad button thread the environment
locale; the button hint is now optional, nil meaning
the localized default. English rendering is unchanged
byte-for-byte.

Verification: anchor assertions, swift_balance,
catalog parity 11/11x5 and pre-existing-entry equality.
UNVERIFIED-ON-APPLE (Linux, no Xcode).

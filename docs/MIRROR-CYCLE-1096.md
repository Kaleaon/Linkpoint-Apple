# Mirror cycle 1096 (iOS leg)

Android 33abd6b1..6cc13fa3 (ahead 18 with merges; head had
moved to f70d9cb0 by probe time): d7074bcc gesture re-drive
already landed on iOS as s1995 77e7bc9d, which is also the
Apple origin delta f074e89f..77e7bc9d audited this cycle
(GestureFetchRedrivePolicy, no duplicate). Of the remaining
Android work, e53210a5 (PR #5647, hardware soft-key dispatch
during text focus when IME is hidden) is the bounded genuine
contract; the Brutalist themed-primitive, compact-overlay,
keypad-terrain, and themed slider/switch trains stay queued.

iOS has no soft keys, so the contract is translated, not
copied: `HardwareCommandTextFocusPolicy` in
`WorldInputFocus.swift` gates hardware/external-keyboard
command dispatch. A command may dispatch while a text field
holds focus when the software keyboard is hidden (external
keyboard) and the action allows it (`allowDuringTextInput`,
default true as on Android); a visible software keyboard
refuses outright so composition is never stolen. Legend-slot
tone follows the origin precedence (empty/legend-only stay
foreground, disabled dims, opted-out dims during text focus),
and the text-focus reference count clamps release at zero.

Preserved origin asymmetry, flagged not fixed:
`ignoreTextInputLock` bypasses the registered/external focus
lock but never a focused text editor.

Catch-up: host wiring (software-keyboard visibility producer,
legend bar publishing tracker state, command-key routing),
LocalMesh host, fileExporter failure arms, PipBoy host,
segmented/SeeAVs/badge hosts, on-device. UNVERIFIED-ON-APPLE
(no Xcode here; balance + replica checks only).

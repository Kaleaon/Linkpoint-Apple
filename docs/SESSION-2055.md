# Session 2055 — phone sheets on shared compact chrome

Android head 5b892cde is a robolectric qualifier
fix with no iOS contract; queued a51712c8 taken
(997bee73 compact headers already landed as
mirror c1138). a51712c8 unifies five phone sheets
(bulk-content permissions, proxy settings,
quick-prefs edit, texture console, world
gestures) onto the shared compact chrome:
compactHeightScrollAdaptive on bulk/proxy/quick,
compact body header reserves (quick-prefs
124 pt; texture console 320 pt at font scale
>= 1.5 else 160 pt), subtitle/close identifiers
forwarded through the shared sheet, close
enabled when canDismiss or a dismiss-blocked
handler exists, a single close identifier
(explicit else tool_panel_close), and wrapping
flow action rows with compact spacing and no
weight spacer.

PhoneSheetCompactChromePolicy in
SheetPaneTitlePolicy.swift mirrors those inputs
as pure policy. Identifiers become accessibility
identifiers on iOS; the 44 pt close target and
VoiceOver order are untouched.

UNVERIFIED-ON-APPLE (no Xcode on this host).
Host adoption owed: the five sheet hosts consume
spec/close/flow verdicts; mac phone-sheet seam
owed at the gate, staged-only.

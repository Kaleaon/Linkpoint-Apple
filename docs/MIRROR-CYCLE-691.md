# Mirror cycle 691 — iOS

Origin deltas: Apple b342946e..dc54867d is session 1417's
SwiftFormat final layer (whitespace/import-order only,
Apple-internal, nothing to mirror). This leg advances the
G-690-1 catch-up from cycle 690 (Android PR #1263 themed-
button state semantics): first call-site adoption.

Landed: the five QuickPrefs single-choice groups — presence
status, movement style, joystick axis, camera preset, sky
preset — now apply
`themedButtonStateSemantics(.make(selected:role:.radioButton))`
instead of a bare conditional `.isSelected` trait. Selected
rows keep the VoiceOver selected trait, unselected rows
claim none, neither claims toggle or a value; the radio
role is recorded in the semantics value (SwiftUI has no
radio trait, so it renders button + selected, matching
AccessibleRadioRow). Touch targets, tint, identifiers and
actions are unchanged. One XCTest pins the radio-group
contract.

Catch-up G-690-1 remainder: icon-toggle active-container
rendering + menu-item adoption; G-689-1 inline transcript
host; Android burst remainder (BoM layer order, Land
Impact/Script Info, voice resume, grid-scoped reminders,
TextureEntry face copy/paste, PRs #1247/#1293/#1333/#1338/
#1364/#1378/#1424/#1432) still queued.
UNVERIFIED-ON-APPLE (no Xcode; balance/replica only).

# Mirror cycle 690 — iOS

Origin deltas: Apple 214f6f2f..443a5e55 is session 1415 wiring
the c689 banner retry/acknowledge host hooks (already iOS,
nothing to mirror; s1416 then landed the common.view inventory
route 975e7882, leaving inline transcript host as the G-689-1
remainder). Android 9d5c8129..123faef7 is a 55-commit Stitch
burst; pc 8e48c5e2..e66b5e2b and design fab5d7bd..f09581ce are
theme/a11y/catalog work. This leg mirrors one bounded Android
contract: PR #1263 themed-button state semantics (9533af2b +
46311940).

Landed: `ThemedButtonStateSemanticsPolicy.swift` — optional
checked/selected/stateDescription/role builder (all-nil builds
nothing, checked+selected rejected, menu items selection/state
only), VoiceOver trait/value derivation (.isToggle/.isSelected,
state description wins over on/off), icon-toggle
active-container policy (defaults to checked, explicit override
either way, disabled outline 0.38, 44pt iOS target vs Android
48dp), and a SwiftUI `themedButtonStateSemantics` modifier.
8 XCTest mirroring the Android vectors.

Catch-up G-690-1: adopt the modifier at themed button/icon/
menu call sites + active-container rendering; G-689-1 inline
transcript host; Android burst remainder (BoM layer order,
Land Impact/Script Info, voice resume, grid-scoped reminders,
TextureEntry face copy/paste) queued.
UNVERIFIED-ON-APPLE (no Xcode; balance/replica only).

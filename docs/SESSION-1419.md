# Session 1419 — iOS

CI verdicts at session start: e7457824 (s1418 menu-item
adoption) Swift Lint & Format 49966128701 + Lint 49966128578
queued, Appetize 49966128512 pending; 31e4790f (c691) lints
queued, Appetize cancelled; dc54867d (s1417 format layer)
lints queued, Appetize cancelled. b342946e (c690) finals:
Swift Lint & Format failure predates the dc54867d format
fix, and Lint failure is the Swift-file reachability step —
the c690 policy file had no call site yet; c691 QuickPrefs
and s1418 LanguagePicker adoptions are the reachability
fix, proof owed on the queued runs. SwiftFormat proof,
SwiftLint strict first run and Appetize verdict still owed;
no new failure layer beyond those two explained ones.

Landed (G-690-1 remainder, icon active-container rendering):
ThemedIconButtonActiveContainer gains fillOpacity (0.14
tonal fill while active, clear while inactive) and a SwiftUI
rendering modifier themedIconButtonActiveContainer(_:tint:)
— tonal fill + 1pt outline at the policy border opacity
(0.38 while disabled) and the 44pt minimum target, so
icon-toggle state is never tint alone (Android
ThemedIconButton, 46311940). First adoption: the VoiceMixer
mute toggle renders the container checked while the
microphone is live, tinted with the live-microphone colour,
outline dimmed in the same listen-only/no-permission state
that disables the button (extracted microphoneToggleEnabled,
disabled condition unchanged). Label, icon, tint, identifier
and action unchanged. One XCTest pins fill/border/target.

iOS shell rendering of the c690 policy; Android already has
the treatment (PR #1263), nothing new to mirror.
Catch-up: mute-toggle checked semantics adoption, further
icon-toggle container adoptions; G-689-1 inline transcript
host.
UNVERIFIED-ON-APPLE (no Xcode; balance/replica only).

# Session 1690 - Gestures manager play gating

Apple head a86b25b8 (mirror c856 chat-trigger mute);
CI a86b25b8/4012b2ab Swift Lint + ShellCheck failure
class, Appetize pending/cancelled. Android unchanged
31c40108, no new contract.

Closed the c856 disclosed remainder: GesturesView
(the manager) Play was not gated by the
gestures_enabled master toggle, so a muted user
could still play from the manager while the
quick-play sheet (s1689) and chat triggers (c856)
were suppressed. The manager now reads the same
gestures_enabled @AppStorage key (default on),
shows the localized muted banner from the s1688
quick-play labels while off, and disables its Play
buttons through the same WorldGesturesQuickPlayPolicy
the sheet binds. Activation toggles, search, Edit,
and New Gesture stay usable while muted (Android
keeps active gestures saved; only playback pauses).

UNVERIFIED-ON-APPLE (no Xcode here).

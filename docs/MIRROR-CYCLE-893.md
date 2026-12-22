# Mirror cycle 893 (iOS) - Chat typing Settings binding

Apple d4e719d7..22099709 is s1732 alone (typing
preferences wired into SocialChatStore): iOS-origin
contract out, not duplicated. Android
3ce1991e..02c81807 is one pure CI refactor extraction
(call-alert / flexi-stepper / prefs look presets), no
iOS shell contract. Queued bake-hash c69a200d audited:
Android LegacyBakeHasher is now v3, hashing only the
visual-param wire indices owned by each layer's
contributing wearables (distinct, sorted, big-endian
index + byte), wearables in layer order with type-code
byte + effective UUID, MD5 to UUID. iOS has no hasher
and no wireIndicesFor table (non-shape slider specs
arrive as input, WearableCodecPolicy), and its
registry head contributors still include hair where
Android HEAD does not; mirroring v3 faithfully needs
that table first, so it stays queued, not faked with
a prefix bump alone.

Landed instead the Settings binding s1732 owed:
PresenceSettingsView gains the three Android 546aec92
toggles under the existing sendTyping switch, using
the c891 ChatTypingToggleLabels (title + on/off
summary, in-app locale) as AccessibleSwitchRows
(44 pt touch floor, single-window Form, safe areas).
State seeds from the store's chatTypingPreferences
passed by all four call sites; each flip applies
through SocialChatStore.setChatTypingPreferences,
which persists under the Android keys and flushes
IM_TYPING_STOP when sendIm is disabled mid-typing.
The legacy per-account sendTyping gate stays separate
and both IM gates must allow a start. Local-chat and
animation producers still owed, disclosed; those two
toggles persist and gate nothing yet. No new i18n
keys, no packet invented.
UNVERIFIED-ON-APPLE (no Xcode here).

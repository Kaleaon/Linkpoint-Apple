# Session 1732 (iOS) - Chat typing preferences wired into SocialChatStore

CI: 85bcc5b2 Lint + Swift Lint + Appetize all
completed/failure (standing); d4e719d7 Lint
completed/failure, Swift Lint + Appetize queued at
session start. Android f7170708..3ce1991e is two
pure CI refactor extractions (oversized-file ceilings,
local box-probe binding), no iOS shell contract.

This wires the c892 policy into the store it was owed
to. ChatTypingPreferencesStore loads/saves the three
preferences in UserDefaults under the Android Prefs
keys verbatim (missing key = default on, explicit
false honoured). SocialChatStore loads them at init,
exposes setChatTypingPreferences (persists; disabling
sendIm mid-typing flushes IM_TYPING_STOP for every
active partner via the c892 transition policy), and
sendImTyping now requires BOTH the existing per-account
presence sendTyping toggle AND the new sendIm
preference before a start goes on the wire. Stops stay
never gated: an active partner always gets its stop.
The two IM gates are independent and both must allow;
neither toggle silently overrides the other.

Still owed, disclosed: Settings form binding for the
three c891-labelled toggles, local-chat typing producer
+ sendLocal gating, and avatar typing-animation
producer + playAnimation gating (no iOS producers yet,
so those two preferences persist and gate nothing yet).
No new i18n keys, no packet invented.
UNVERIFIED-ON-APPLE (no Xcode here).

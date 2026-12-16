# Mirror cycle 655 - iOS leg

CI first (G-654-1): on f74a50bf, Swift Lint & Format
49745743322 and Lint 49745743374 completed/success;
Appetize 49745743270 was still in progress. The Apple
loop (s1366) had already landed the next Appetize
layer as 8c1618d7 on f74a50bf, so this leg parented
onto 8c1618d7 (its Lint 49748767936 success; Swift
Lint & Format 49748768047 queued, Appetize
49748768124 pending at leg start).

Target: reconnect-token parity (Linux c654
exactly-once retry token, mac c654 per-window attempt
token), translated to iOS parameters - single-window
touch, one disconnected banner surface, scene
background/foreground, logout/login. Initial connect
already had attempt identity (c653 retention) and
the banner retry was exactly-once per presentation
(c646); reconnectSession itself had neither. Its
callback guarded only on the state still being
.disconnected, so a late or duplicate terminal could
land on a newer disconnect episode.

Landed: ReconnectAttemptToken655 (monotonic token,
supersede at dispatch, exactly-once terminal,
invalidate on logout/live-state clear, secret-free,
never persisted) wired into SessionBridge
reconnectSession (minted at LoginClient dispatch,
verdict checked before any state write) and into
logout()/clearLiveSessionState() beside the c653
retention clear. Vectors in
ReconnectAttemptToken655Tests; pbxproj registered.

UNVERIFIED-ON-APPLE (no Xcode here); CI/Appetize
verdict owed on the landing commit.

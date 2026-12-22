# Session 1791 - blocked_tport teleport refusal classification

CI bad8a21e (s1790): Lint completed/failure,
Swift Lint + Appetize queued; 12870e75 (s1789)
all completed/failure (standing class).
Android 1ccbe86f..6b7c83c9 ahead2: 60832571
blocked_tport teleport refusal surfacing +
arrival retry, 6b7c83c9 chat transcript
extraction. Took 60832571's classification half.

Erin on Android 2.0.594 entered Ahern, the 12s
arrival timeout re-sent the teleport, and the
grid's blocked_tport refusal surfaced raw and
auto-filed as a bug. iOS had the same hole:
TeleportFailurePolicy knew "blocked" but not
"blocked_tport", and any unknown *_tport token
fell through to raw prose, expected=false,
auto-report eligible.

Landed Android parity (Models.kt
TeleportMessages + TeleportModalSheet mapping):

- codeBlocked = "blocked_tport", in
  allReasonCodes (13 -> 14).
- Aliases blocked_tport / teleport_blocked /
  blocked_teleport -> codeBlocked with Android's
  blocked message verbatim, expected, never
  auto-filed, raw token never shown.
- Any other normalized *_tport token -> generic
  Android refusal message, reasonCode = the
  normalized token, expected. Canonical table
  still wins first (invalid_tport unchanged);
  non-tport unknown prose stays unexpected.
- Catalog session.teleport.error.blocked_tport
  x11 copied from access_denied, because Android
  UI maps CODE_BLOCKED to the access_denied
  string resource; policy message stays the
  fallback. Catalog 6341 -> 6342, pre-existing
  entries unchanged by parsed comparison.
- 2 XCTest; 13-code catalog/store tests renamed
  to 14 (they iterate allReasonCodes).

Not taken: 60832571's arrival-retry extension
(RegionHandshake entered -> extend arrival
budget instead of re-sending). iOS shell has no
arrival resend/handshake state (TeleportStore /
TeleportRecoveryPolicy checked); movement is
base-owned, so that half is owed in
linkpoint-base, disclosed not faked. Sitting
feed also checked: AvatarLocomotionFlagsStore
call sites are still unwired, so feeding
toggleSit would guess -- stays owed.

Owed: base arrival-retry extension, region-
access provenance + maturity feed, overhead
chat-bubble surface+consumer, wizard
coordinator closures, scene adapter/hooks,
sitting-state feed, floater entries/dock
active, on-device.
UNVERIFIED-ON-APPLE (no Xcode on this VM;
balance + replica checks only).

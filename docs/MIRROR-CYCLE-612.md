# Mirror cycle 612 (iOS) - Android PR #851 teleport classification + AgentUpdate ordering

Origin: Android PR #851 merge `ae14ae9f` - `6fbd5698` (teleport
`invalid_tport` classification/localization/auto-report policy +
attempt-guarded completed dismiss) and `09a79d41` (initial
AgentUpdate snapshot encoded before CompleteAgentMovement).

Audit at Apple `9e1c58ee`: no `invalid_tport` / `TeleportMessages`
/ `expectedUserError` anywhere; `TeleportSessionStore` surfaced raw
core reasons in the single-window sheet, `mapTeleportSessionState`
drops core reasonCode (attemptId 0), and the shell never encodes
AgentUpdate/CompleteAgentMovement (base-owned).

Landed (iOS parameters: touch, single-window, safe areas,
lifecycle; not copied from macOS):

- `Linkpoint/TeleportFailurePolicy.swift` - all 13 canonical codes
  (5 new: invalid_tport, no_response, couldnt_start_teleport,
  too_many_requests, no_home), Android alias sets/messages/prose
  fragments verbatim, `session.teleport.error.<code>` localization
  keys with English fallback, auto-report ineligibility for
  expected rejections, completed-dismiss attempt guard, and the
  AgentUpdate entry-ordering validator.
- `TeleportSessionState.reasonCode` / `expectedUserError`;
  `failTeleportSession`, `syncFromCore`, and `adoptCoreSession`
  classify failures so raw tokens never reach the sheet;
  `clearCompletedSession(completedAttemptId:)` guards delayed
  clears against a newer attempt.
- `LinkpointTests/TeleportFailurePolicyTests.swift` (dual-import),
  pbxproj registration.

Catch-ups: G-612-1 fr/ja catalog entries for the 13
`session.teleport.error.*` keys (English fallback until then;
Android shipped 11 locales, iOS catalog is en/fr/ja) + session-error
auto-report gate call site; G-612-2 base-pin/live proof that
enterSimulator snapshots AgentUpdate before CompleteAgentMovement
(shell cannot encode it) + on-device teleport-failure sheet check.

UNVERIFIED-ON-APPLE (no Xcode; Appetize owed).

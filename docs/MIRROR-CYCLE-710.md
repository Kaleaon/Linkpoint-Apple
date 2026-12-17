# Mirror cycle 710 (iOS) -- kicked disconnect acknowledge-only

Android `1d748ee8..9235d34d`: `a107f250` is a test-timeout
alignment (nothing to mirror); `9235d34d` makes the kicked
disconnect banner acknowledge-only. `DisconnectNotice` there
dropped `ViewerNotice.Disconnected.kicked`, so after a kick
the login banner still offered Reconnect, the dismiss X, and
retained chat even though auto-reconnect was cancelled and
`userWantsConnected` cleared. The fix carries `kicked`
through the notice and gates the banner on a pure
`disconnectBannerActions` policy: kicked shows only
Acknowledge (back to the login form) under the title "You
were disconnected"; an ordinary drop keeps reconnect,
dismiss, and retained chat.

Apple `81e809e6..3a725b59` is session 1448 (SwiftFormat
conformance + biometric preference save seam), iOS origin --
nothing to re-mirror. The biometric settings toggle owed
from cycle 709 stays queued behind this genuine delta.

iOS had the same hole: `handleSimulatorKick` recorded the
notice through `recordUnexpectedDisconnectNotice` with no
kicked flag, and the login banner always offered Reconnect
(when submittable) plus dismiss. This landing mirrors the
contract in iOS parameters:

- `NetworkHandoverRecoveryPolicy.DisconnectNotice` gains
  `kicked` (default false, existing constructions unchanged),
  `bannerMessage` (kicked title ahead of the detail; ordinary
  drops keep the detail alone), and `primaryBannerLabel`
  (Acknowledge vs the reconnect label). Title/label constants
  follow the existing `disconnectTitle` English-constant
  pattern; no catalog keys exist for this banner yet.
- `DisconnectBannerActions` + `disconnectBannerActions`
  mirror the Android truth table exactly, including the
  retained-chat parameter.
- `SessionLifecycleStore.recordUnexpectedDisconnectNotice`
  takes `kicked` (default false); `handleSimulatorKick`
  passes true. Auto-reconnect cancellation was already
  handled by the kick gate and is unchanged.
- The login banner (`LoginView`) gates on the policy: a kick
  shows the single Acknowledge control
  (`login_disconnect_acknowledge`, 48pt via
  `ActionErrorBanner`) returning to the login form, with no
  Reconnect and no dismiss; an ordinary drop is unchanged.
  iOS has no retained-chat control on this banner yet, so
  the host passes `hasRetainedChat: false` -- the
  post-disconnect retained-chat strip remains the G-698-1
  remainder.
- One XCTest mirrors the Android vectors plus notice
  defaults, banner message, and primary label.

UNVERIFIED-ON-APPLE: Linux sandbox, no Xcode; verified by
swift_balance, exact anchors, a Python replica of the
truth table, and CI on the landed head. On-device/VoiceOver
check of the kicked banner still owed. Next: biometric
settings toggle + threshold picker (cycle 709 catch-up),
localized disconnect strings, G-698-1 retained-chat strip.

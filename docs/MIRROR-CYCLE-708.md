# Mirror cycle 708 (iOS) — blocked-dismissal feedback

Android delta `b7d4350c..10b9dccd` (2 commits):

- `9f106df2` announces incoming conference chat in the
  open conference. iOS has no conference model (cycle
  707), so there is nothing to announce into; not
  mirrored.
- `10b9dccd` gates Linden payment dismissal during
  biometric authentication: a generation guard drops
  superseded/post-dismissal prompt callbacks, dismissal
  locks while authenticating, and blocked dismissal
  (payment + ObjectBuy) surfaces feedback via
  `onDismissBlocked`, with Escape routed to the handler
  even while locked.

iOS translation: there is no biometric prompt in the
iOS payment modal (submit is synchronous), so the
generation guard and authenticating lock have no host
yet (catch-up G-708-1: land them with a Face ID /
Touch ID gate, including its usage-description and
entitlement parameters). The blocked-dismissal half
is real here and lands:

- `CommerceConfirmationPolicy.escapeRoute` — Escape
  always reaches the handler; it dismisses only while
  the policy allows, otherwise it routes to blocked
  feedback. The modifier's Escape button is no longer
  disabled into silence.
- `linkpointCommerceConfirmation(onDismissBlocked:)`
  carries the callback; ObjectBuy wires it to its
  existing feedback line with the existing
  "Processing…" submitting title (Android's
  `commerce_object_buy_processing`), no new string.
- Swipe dismissal has no blocked callback in SwiftUI
  and stays silent; explicit Close/Cancel stay
  disabled while submitting, as before.
- 1 XCTest: the escape-route table.

Apple delta `57a2b7db..efd27bdf` was session 1444's
SwiftFormat conformance, already iOS; session 1445
(`ccd419e1`, TeleportFailed recovery raise) landed
mid-cycle and this leg re-chained onto it.

UNVERIFIED-ON-APPLE: Linux sandbox, no Xcode; verified
by swift_balance, exact anchors, and CI on the landed
head.

Catch-up G-708-1: biometric payment gate + attempt
guard host; G-702-1 texture/landmark remainder;
G-698-1/G-701-1 remainders.

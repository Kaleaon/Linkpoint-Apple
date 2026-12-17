# Mirror cycle 688 (iOS) - LocalizedMessagePresentation view binding

Origin delta 3a5bd0e2..4a64c8fb is session 1412's SwiftFormat sweep
(Apple-internal CI conformance, nothing to mirror), so this leg
advances G-687-1: bind the c687 presentation policy in the mounted
notice surface.

- `ViewerNoticeItem.localizedPresentation` bridges a queued notice
  to its defined iOS presentation by catalog key.
- `LocalizedMessageBannerRouting.visibleBannerItems` applies the
  policy's preemption rule to the banner stack: while a
  session-ended blocking alert is queued, only alert notices
  render; otherwise every notice keeps its existing banner route
  (inline-transcript keys stay visible until a transcript host
  adopts them - never silently dropped).
- `ViewerNoticeBannerView` renders the routed stack and gives
  alert-focus notices the VoiceOver modal trait; banner notices
  announce in place. Message text already wraps at Dynamic Type
  sizes (`fixedSize(horizontal: false, vertical: true)`), so the
  reason argument is never truncated.
- Routing/bridge XCTest vectors added.

Still queued (G-688-1): retry/view action callbacks, explicit
OK-to-login alert dismissal, inline transcript host, CI/Appetize
verdicts on this head. UNVERIFIED-ON-APPLE (Linux sandbox;
swift_balance + python replica + exact-anchor asserts only).

# Mirror cycle 687 (iOS) — LocalizedMessage presentation mapping

G-686-1 landed: the c686 staged spec's iOS presentation table for
the seven c684 LocalizedMessage factories, as pure Swift policy
(`LocalizedMessagePresentation.swift`) plus a one-banner-at-a-time
state reducer (same-key coalescing, session-ended alert preempts
banners, banners suppressed under an alert, transcript notices
persist through banner dismissal, offer dismissal leaves the offer
actionable in inventory). Session 1410 had already landed the
ViewerNoticeKey descriptor rewire (684e552f); this is the surface
routing layer on top of it. Rendered text still comes only from
userFacingText/userFacingRendered (jargon guard).

iOS parameters: safe-area top banner + retry for recoverable
session trouble, blocking alert + explicit OK to login when the
session ended, inline transcript notices for chat failures,
non-blocking banner + View for inventory offers; VoiceOver
announce vs alert focus per surface. Translated for touch /
single-window / safe areas, never copied from macOS or Android.

Catch-up G-687-1: bind the policy in the banner/alert/transcript
views (Dynamic Type wrap, never truncate the reason argument);
voice-surface factory rewire and SwiftFormat sweep remain from
session 1410's next list; CI/Appetize verdicts on this head.
UNVERIFIED-ON-APPLE (no Xcode in the mirror sandbox).

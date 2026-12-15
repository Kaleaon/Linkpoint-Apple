# Mirror cycle 628 — iOS leg

No new landing at cycle start (Apple e59a80b4); s1321 landed
the declared-length watchdog b5b3426e during the leg after
Appetize 49591053599 on e59a80b4 still timed out the two
declared-length HttpResponseCap tests (G-627-1: header
fallback never reached, CFNetwork defers didReceive-response
on a headers-only stall). Appetize on b5b3426e in progress at
audit time; verdict owed (G-628-1), next layers Text 45>35,
Wearables/bulk timing, XCFramework/SwiftFormat generic.

Audit vs Linux c627 contract D-C627-1..5 at b5b3426e:
- Forwarding precedence task > session-task > session
  (challenge) > default, presence via responds(to:),
  completion to BOTH: verified in BoundedDataDelegate.
  willCacheResponse / didBecomeDownloadTask /
  didReceiveInformationalResponse have zero implementers
  repo-wide (code search), so no guard is dropped today.
- Defaults: redirect follows original request, challenge
  performDefaultHandling, need-body-stream nil,
  send-progress/metrics drop: verified.
- Streaming cap: accumulate-before-append, offending chunk
  never appended, exact cap succeeds, body-before-headers
  faces limit 0: verified.
- Exactly-once: finish nils the continuation under lock;
  an early cap rejection keeps its outcome through
  completion; self-retain released only at completion.
- Cancel mapping: caller-cancel + transport .cancelled
  maps to CancellationError; transport cancel alone stays
  a failure; success without response is badServerResponse.

Gap found and fixed: declaredLength returned
expectedContentLength before the identity-encoding check,
so an encoded (gzip/br) response fed its COMPRESSED length
to the upfront cap check that governs decoded bytes —
inconsistent with the c627 header fallback and the s1321
watchdog countOfBytesExpectedToReceive fallback, both
identity-only. Encoding is now checked first on every
path; encoded bodies keep -1 and rely on streaming
enforcement over decoded bytes. Unit tests added
(testDeclaredLengthIdentityOnly628; the function had none).

UNVERIFIED-ON-APPLE (no Xcode here); Appetize verdict owed.

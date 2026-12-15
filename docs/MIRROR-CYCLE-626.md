# Mirror cycle 626 — iOS leg

Origin range a3f3a2ff..5afa436e is one test-only commit
(s1317 SessionModal my-profile loadState pin to
`.unavailable("Not connected to Second Life.")`, 1 file +2/-2,
no PR, no releases) — verified correct, nothing to mirror.

Fallback G-625-1, next Appetize layer: the two
HttpResponseCap declared-length tests timed out because
`URLSession.bytes(for:)` does not resume until body bytes
arrive, so the declared-length check never ran on headers
alone. `boundedData` now runs through a private
`BoundedDataDelegate`: `didReceive response` applies
`effectiveCap` + `checkDeclaredLength` and cancels on
headers alone; `didReceive data` accumulates against the
limit. Redirect/challenge/body-send/metrics/completion
callbacks forward to the caller's task delegate first, then
the session delegate (endpoint redirect guard), so taking
over the task delegate drops no guard. CachingHttp's Apple
branch routes through `boundedData(delegate: redirectDelegate)`
with the same cap-error to `tooLarge` mapping; its Linux
branch is untouched. Design credited to Apple session s1318
(verify-passed at 5afa436e, held for this cycle).

Verification: swift_balance ([], 0) on both Swift files via
vectors.py import, python replica PASS (declared 200/500
reject-on-headers, chunked exceed, exact cap).
UNVERIFIED-ON-APPLE — no Xcode here; Appetize verdict owed.
Catch-up G-626-1: Appetize/SwiftFormat/XCFramework verdict
(remaining Text 45>35, timing flakes); G-626-2 on-device.

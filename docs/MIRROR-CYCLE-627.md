# Mirror cycle 627 — iOS leg

Origin: Apple bb359eb4..49b22629 (1 commit, no PR, 1 file +13/-13):
optional-call syntax for forwarded URLSession delegate methods in the
boundedData collector. Apple-internal Swift compile fix; nothing for
other shells to mirror.

Appetize 49586348496 on 49b22629: compile layer past, tests run, but
the two declared-length HttpResponseCap tests still time out (-1001).
Chunked-abort and exact-cap boundedData tests pass, so the collector
delegate fires and sets its limit; the declared check therefore saw
`expectedContentLength <= limit` — URLProtocol-supplied responses
report -1 there even with a Content-Length header, so the upfront
rejection never ran and the stalled body hung to timeout.

Fix: `HttpResponseCapPolicy.declaredLength` falls back to the
Content-Length header when expectedContentLength is unknown, for
identity-encoded responses only (a compressed declared length is not
the decoded length the cap governs; streaming enforcement still
applies to encoded bodies). The collector uses it for both the
upfront check and initial buffer capacity.

UNVERIFIED-ON-APPLE (no Xcode here); Appetize verdict owed on the
successor. Remaining Appetize layers: localization Text 45>35,
Wearables/bulk timing flakes, XCFramework/SwiftFormat generic.

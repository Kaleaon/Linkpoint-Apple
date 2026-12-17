# Session 1455: LlsdXmlCodec parseIntValue overflow trap

CI verdicts first: b0c52cf6 (s1454) Appetize
cancelled, Lint + Swift Lint & Format queued;
75e5b877 (mirror cycle 714) Appetize cancelled,
Swift queued, Lint workflows FAILURE at the
"Verify Swift file reachability from LinkpointApp"
step; 9fd16c20 (s1453) Lint success, Appetize
cancelled, Swift still queued. Main had moved
29 commits past b0c52cf6 through the merge sweep
(#277-#336: conference IM, LLSD codec extraction,
confirmation-policy wiring, outfit lookbook card,
release isolation); head runs all queued/pending.

SellLand seam probe (queued G-701-1 remainder):
code search still finds no sellLand/sellParcel/
parcelSell verb or host in the shell — SellLand
remains unhosted and nothing was invented.

Chunk: residue in the newest surface.
LlsdXmlCodec (extracted by sweep #336) parses
server-supplied LLSD scalars for the upload /
material capability clients. parseIntValue fell
back to Int(doubleValue.rounded()) for any finite
Double — Swift's Int(Double) traps when the value
is outside Int range, so a capability response
carrying "1e30", "-1e30", "9223372036854775808",
or any long digit run in an integer field crashed
the parse instead of yielding nil like every
other invalid value.

Fix: Int(exactly: doubleValue.rounded()) — in-range
rounding is unchanged (10.6 still 11), out-of-range
returns nil. Four assertions added to the existing
parseIntValue XCTest.

Verification: python replica of the range rule,
swift_balance via vectors.py import on touched
Swift, exact-anchor subs, tree/commit readback.
No Xcode in this sandbox — UNVERIFIED-ON-APPLE.
iOS shell codec hardening; Android's LLSD parse
is its own code, nothing to mirror.

Catch-up: c714 Lint reachability failure verdict
on a later head, SellLand host (needs sell verb
seam), G-702-1 texture/landmark-insertion/Pencil
hosts, G-693-1 renderer host, burst #1546,
on-device Buy Land swipe/Escape + badge/
transcript VoiceOver.

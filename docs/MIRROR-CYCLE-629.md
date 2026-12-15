# Mirror cycle 629 - iOS leg

Origin: `a1a0b9748387b4215bf330e69357175bcbfc4678` past
`628ebab4` (s1322, Apple-internal, nothing to mirror):
collector finishes with the cap error before cancelling at
all three rejection sites (watchdog, streaming exceed,
declared-length delegate), mock stub delivers headers
asynchronously. Contract for other platforms: a cap verdict
must win over the transport cancel it triggers; never let
cancel-first ordering surface CancellationError instead of
the cap error. Defect not to copy: assuming task.response
or async URLProtocol delivery proves headers-only rejection.

Appetize 49600817660 at a1a0b974 completed/failure:
declared-200 CancellationError (sim+macOS), declared-500
-1001 timeout (sim) / CancellationError (macOS) -- async
delivery falsified; remaining Text 45>35, Wearables timing
85/190>75ms, XCFramework/SwiftFormat generic, Lint success.

This leg: declared-length stubs send one body byte after
headers, the flush chunked/exact-cap tests prove, so the
delegate declared-length rejection is exercised before the
body is consumed or loading finishes. Pure headers-only
delivery remains the real stack's delegate contract, which
URLProtocol cannot prove; the stub now says so instead of
hanging. UNVERIFIED-ON-APPLE; Appetize verdict owed
(G-629-1), on-device proof G-629-2.

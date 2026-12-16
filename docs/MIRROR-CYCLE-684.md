# Mirror cycle 684 (iOS) — LocalizedMessage call-site adoption

G-683-1 first slice, staged cycle 684 (GitHub API
rate-limited) and landed cycle 685 on parent
02a7d023c84bae6857976cf2d1a79004037197a6 (c683
LocalizedMessage descriptor).

New pure-Swift `Linkpoint/LocalizedMessageCallSites.swift`:
typed factories for the session/chat error surfaces named
first in G-683-1, emitting canonical base StringKeys keys
with named arguments instead of raw strings —
`session.caps.unreachable` {reason},
`session.circuit.no_answer`,
`session.disconnected.by_simulator`,
`session.disconnected.no_response`,
`chat.session.closed_reason` {reason},
`chat.invite.failed` {reason}, and
`inventory.offer_received` {name} (keys/args copied from
base StringKeys/StringsTable at 1d7b1ed6). Guarded renders
(`userFacingRendered` / `userFacingText`) apply the base
protocol-jargon list at the surface, substituting the
caller's plain-language fallback when resolved copy or a
substituted argument would expose protocol detail.
`LinkpointTests/LocalizedMessageCallSitesTests.swift` pins
keys/args, base en/fr/ja rendering, and the jargon fallback.
Registered in the Xcode project (app + test targets, pbxproj
ids A1B2C3D4E5F68401-04 after the c683 LocalizedMessage
lines); SwiftPM auto-discovers both files.

Key-form reconciliation (cycle 685, against base
1d7b1ed699f585dc44212188ff2902e237660768): base
`INVENTORY_OFFER_RECEIVED = "inventory.offer_received"`, so
the c683 test key `inventory.offer.received` was wrong;
`LocalizedMessageTests.swift` is corrected to the canonical
key in this landing. All seven factory keys already exist
in `Linkpoint/Localizable.xcstrings` (verified cycle 685),
so no catalog edit was needed.

Still owed: rewiring the existing voice/session error call
sites onto these factories, and CI/Appetize verdicts.
Catch-up G-685-1: call-site rewiring + CI/Appetize.
G-682-1 and G-678-1/G-679-1 remain.

UNVERIFIED-ON-APPLE (no Xcode on this VM; balance + replica
checks only).

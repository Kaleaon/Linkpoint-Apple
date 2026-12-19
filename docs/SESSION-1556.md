# Session 1556 — WorldMapGridSearchTeleportTests MainActor cluster

CI on a9a2de93: Lint workflows SUCCESS, Swift Lint FAILURE
(pre-existing SwiftFormat), Appetize FAILURE — simulator SwiftPM
test compile down to 106 unique Swift errors (from 121; the
PoserAnimEncoderAndSellLand cluster from session 1555 cleared).
Largest remaining cluster: WorldMapGridSearchTeleportTests, 14
errors, all in
`testTeleportStoreForwardsTypedRequestAndHydratesClassifiedAndLand`.

`TeleportStore` is `@MainActor` and `isSessionConnected` is a
computed property over the private `hasActiveSession`, so the
test now follows the in-file precedent
(`testTeleportStoreDirectorySearchHandlerAndLocalCacheFallback`):
`@MainActor` + `async`, `bindSession(gridKey:name:)` instead of
assigning `isSessionConnected`, and `await Task.yield()` after
each call whose completion hops through `Task { @MainActor }`
(`performGridSearch`, `hydrateClassifiedDetail`,
`hydrateLandSaleDetail`) before asserting on the results.
`performGridSearch` also stamps the store's account maturity
(default `.adult`) onto the effective request, so the test pins
`accountMaturityProvider` to `.moderate` to keep the
forwarded-request equality assertions honest. The cache-hit
second `hydrateClassifiedDetail` call completes synchronously
and needs no yield.

Test file only; nothing to mirror. UNVERIFIED-ON-APPLE (Linux
sandbox, no Xcode) — CI is the compile proof.

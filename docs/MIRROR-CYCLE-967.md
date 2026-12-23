# Mirror cycle 967 (iOS): LindeX quote transport cap

Android b7ee0926..e1cd1abb ahead19 is CI/Gradle/icon
migration only -- no iOS contract. Apple
81b92365..1b9f1d8b is s1830 Experience gateway
cleartext/pinned transport, iOS-origin, verified
already and not duplicated.

Queued parity audit (other raw/currentSession-direct
callers): ParcelAudio already routes non-local
cleartext to its Network.framework load and only
https/local http to URLSession. `LindeXQuoteService`
was the remaining raw-session defect: its parser
rejects replies over 64 KiB, but the default
transport used unbounded `session.data`, buffering
an arbitrarily large reply before that check ran.

Fix: `maxTransportResponseBytes` mirrors
`LindeXQuoteXMLRPC.maxResponseBytes` and the default
transport rides `URLSession.boundedData`, cancelling
on declared/streamed overflow, never truncating.
Endpoints stay https-only agni/aditi; no cleartext
or ATS change. One XCTest pins cap == parser cap.

Still owed: Commerce handler session passthroughs,
deselect verb/signal, local-texture promotion,
on-device. UNVERIFIED-ON-APPLE (no Xcode); CI
pending. Mirror out: mac equivalent at gate.

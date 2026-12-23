# Session 1833 (iOS): default bounded script-source download

CI de168080 pending/queued x3; 79d22995 Lint failure
standing, Swift Lint/Appetize cancelled. Android
1eb1ca12..bd57635c ahead158 Stitch train, no iOS
contract taken.

Same unassigned-seam class as s1831 (notecard) and
s1832 (landmark): `onFetchScriptSource` has no
production assignment, so `fetchScriptSource` always
threw `unsupportedVerb` live and the LSL editor could
open no script -- even though a bounded pinned
`ViewerAsset?lsltext_id=` fetcher already existed in
`NotecardFetchSession`.

Landed: `ScriptViewerAssetURL.build` (policy-validated
both sides, opted-in cleartext validates / strict
rejects, stale `lsltext_id` replaced -- the old inline
builder appended and could duplicate), the existing
fetcher refactored onto it, and the store default
branch downloads through it at the capability cap
when no handler is injected (handler seam unchanged;
no asset id still fails closed, no cap throws
`noViewerAssetCap`). One XCTest pins the builder.
UNVERIFIED-ON-APPLE (no Xcode); CI pending. Mirror
catch-up: mac script-source default at gate; deselect
verb/signal, local-texture promotion, renderer
destroy-loop gated-eviction wiring owed.

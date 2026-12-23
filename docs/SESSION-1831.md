# Session 1831 (iOS): default bounded notecard download

CI e9abb11b pending x3; 1b9f1d8b Lint/Swift Lint
pending, Appetize cancelled. Android e1cd1abb..980bb8f0
ahead40 is Stitch UI/theme merges, no iOS contract.

Commerce handler audit (c967 catch-up): the
`onFetchNotecard` / `onFetchNotecardText` /
`onFetchLandmarkAsset` / `onFetchGestureAsset` /
`onFetchScriptSource` seams receive
`notecardSessionHolder.currentSession`, but no
production assignment exists for any of them -- only
tests. `fetchGestureAsset` already had a default
holder-`boundedData` path; `fetchNotecard` and
`fetchNotecardText` fell through to a misleading
`noSession` error, so notecard reading (and the
embedded-items load-existing save fallback riding
`fetchParsedNotecard`) could never succeed live.

Fix, mirroring the gesture path:

- `NotecardViewerAssetURL.build` (pure, beside the
  embedded-items policy): `?notecard_id=<uuid>` with
  `EndpointSecurityPolicy` validation before and
  after; opted-in cleartext custom-grid caps validate,
  strict grids reject, stale id replaced.
- `fetchNotecardAssetData`: policy-validated URL,
  `notecardSessionHolder.boundedData` at the
  capability response cap (pinned transport for
  cleartext, redirect/TLS policy applied -- never the
  raw `currentSession` passthrough), non-2xx fails
  closed.
- Both completion entry points use it when no handler
  is injected; handler seams unchanged for tests.

One XCTest pins the builder (opted-in cleartext,
strict reject, https, stale-id replacement).

Still owed: landmark/script handler defaults (same
unassigned-seam class), deselect verb/signal,
local-texture promotion, on-device. UNVERIFIED-ON-
APPLE (no Xcode); CI pending. Mirror out: mac
equivalent at gate.

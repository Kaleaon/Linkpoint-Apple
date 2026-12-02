# Mirror cycle 74 — iOS leg: SLurl link + coordinate parsing

2026-12-02 ~13:26–14:00 CST. Target: the SLurl landing on
Linkpoint-Android remote main `9fc18230` (Merge PR #4,
2026-12-02T19:23:16Z; parents `cb2c91d2` + `e8b2af0c`, tree
`d451ccf20ad5a5c4c2890678ce10e66672903d84`) — "Parse SLurl links
and coordinates in login and teleport flows".

## Landed (code)

Remote `1aa98423b60a9b0673810d686cfb05094b12a92a` (local
`dccc576`, tree `f26831448421f6572632bf4a7d22bf5241404098`,
parent = remote head `41e07feb` re-read fresh immediately
before pushing; remote head tree `30ca5cf9` == local parent
tree; ref PATCHed after the expected 422). 8 files, +978/−2.

- `Linkpoint/SlurlParser.swift` (NEW, 417 lines, pbxproj
  `...60139`/`...6013A`) — pure-Swift translation of
  `SlurlParser.kt` + `SlurlDestination` (blob
  `f7bc67808c29c96a9247809cf05f33bb62a702c9`): all link forms
  (`secondlife://`, `sl://`, `hop://`, maps/slurl.com web,
  `app/teleport` + `app/worldmap`, grid-qualified viewer
  SLurls, `uri:Region&x&y&z`, coordinate strings, plain
  regions), defaults 128/128/30, clamps 0…255 / 0…4095.
- `Linkpoint/SessionBridge.swift` (+83) —
  `pendingLoginDestination` / `pendingTeleportPrompt`,
  `handleExternalSlurl(_:)` (disconnected → prefill login
  start + grid key; connected → teleport prompt),
  `consumePendingLoginDestination` / `dismissPendingTeleport` /
  `confirmPendingTeleport` / `teleportToSlurlDestination(_:)`
  (stamps the teleport session; the live call waits on the
  direct-handle verb).
- `Linkpoint/LoginView.swift` (+111) — "Custom region or
  SLurl" start mode: third menu item, live-parsed text field
  (`login_custom_start_input`), stored-`uri:` seeding,
  pending-destination observer.
- `Linkpoint/LinkpointApp.swift` (+46) — `.onOpenURL` →
  `handleExternalSlurl`; "Teleport to SLurl?" native alert in
  ConnectedView (`external_teleport_confirm` /
  `external_teleport_cancel`).
- `Linkpoint/MinimapView.swift` (+56) — "Go to region or
  SLurl" row (`map_destination_input`): live parse + label,
  Go disabled until the direct-handle verb lands.
- `Linkpoint/Info.plist` — `CFBundleURLTypes`:
  `secondlife`, `sl`, `hop` (`app.linkpoint.viewer.slurl`).
- `docs/SLURL-IOS.md` (NEW) — parser forms table, login /
  deep-link / teleport / map flows, divergences D74.1–D74.8,
  base follow-up, first-Xcode-build items.

## Findings

- F74.1 all eleven trunk blobs SHA-verified by recomputation
  (the brief's blob SHAs are 12-char prefixes — the full
  40-char SHAs were resolved from the merge commit's recursive
  tree; the first fetch round 422'd on the short SHAs).
- F74.2 `matchKnownGridKey`'s four keys (osgrid / kitely /
  aditi / agni) all exist in the iOS grid list, so a match
  always resolves on this shell.
- F74.3 no direct `teleport(region:x:y:z:)` Swift export is
  pinned yet — the confirm stamps the session and the live
  leg drives it, exactly as `retryTeleport`'s named-region
  branch already does. No live teleport leg anywhere yet.
- F74.4 GridSplash has NO iOS equivalent — no splash surface
  exists in this shell, so the `typealias` re-export and the
  `SlurlWebView` interceptor have no target (D74.6).
- F74.5 web SLurls are NOT universal links on iOS — that needs
  Linden's apple-app-site-association file on
  `maps.secondlife.com`, which this shell cannot declare for
  Linden's domain (D74.8). Pasting a maps link into the login
  / minimap field still parses.
- F74.6 two vectors-script check-text bugs found and fixed in
  the run (both in the script, none in the Swift): the plist
  "no associated domains" check matched the word in the
  comment, and the doc check used the uppercase heading that
  the doc spells "Base follow-up".
- F74.7 concurrent session 464 (gate re-verification,
  complete ~13:40 CST) closed cycle 73 and noted Android head
  moved to `5d46e3ea` (Stitch custom-OpenSim-grids PR #1);
  the cycle-74 target `9fc18230` is an ancestor of it, so the
  trunk delta is the next mirror target. This leg pushed only
  the cycle-74 piece, not the staged backlog.

## Verification

Vectors `hidden_files/cycle74-ios-mirror-vectors.py` tree
**385/0/0** (R1 all four trunk parser tests transliterated
plus rounding / percent-decoding / grid-key extras; R2 all
eleven trunk blob SHAs from the committed remote `9fc18230`;
R3 Swift sources + raw-string-aware balance scanner over all
82 Swift files; R4 pbxproj `...6013A` max + tree + git
status; R5 OpenSim HTTP 404). No Xcode compile — Apple proof
pending. No live teleport leg — teleport needs a live session.

## Still open

- Direct-handle `teleport(regionName:x:y:z:)` Swift export pin
  (first Xcode build) → live call in
  `teleportToSlurlDestination`.
- `.onOpenURL` delivery of the three schemes on a
  device/Simulator (registration only takes effect from a real
  install).
- Base follow-up: if the parser lands in base commonMain,
  `SlurlParser.swift` becomes a wrapper (name collision —
  rename first).
- The 17 staged pieces land in order via the Apple loop
  (untouched here); cycle-74 close is the coordinator's.
- First Xcode build, Simulator/device login, renderer
  remainder; F383.2 base half; U-67 IN PROGRESS.

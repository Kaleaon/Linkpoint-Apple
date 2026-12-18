# Session 1485 — @shownames/@showloc minimap gating

CI on 8019a647: Lint 50219014859 SUCCESS, Swift Lint &
Format 50219014841 + Appetize 50219014877 FAILURE — the
pre-existing SwiftFormat / XCFramework+guardrails layers,
unchanged (00ceaceb same pattern). Code-search API
rate-limited mid-audit; tree+fetch grep used.

Audit: s1481 gated radar + the docked teleport panel's
current-region row; s1482–s1484 gated chat/IM/group/
notices/offers. The minimap still rendered real names
under both locks: the current-region label on the canvas
and in its VoiceOver summary (`@showloc=n`), and resident
names in the selected-marker canvas labels (edge-arrow and
in-span), the marker VoiceOver label, the marker list rows,
the canvas summary's nearest-marker row, and a promoted
ping's sender in the waypoint row (`@shownames=n` /
`@shownametags=n`). No 3D overhead nametag renderer exists
in the shell yet (the only nameTag hit is the .filamat
material-name chunk), so there is no nametag surface to
gate today.

Landed:

- `MinimapMarker.displayName(hideResidentNames:)` pure
  helper: residents and ping senders anonymise to
  "Resident"; self marker and waypoint flag keep labels;
  nil stays nil with the lock off.
- `textModeRow` / `waypointRowText` / `textModeRows` gain
  a defaulted hide flag (existing callers unchanged);
  the ping sender in the waypoint row anonymises.
  Cross-region waypoint region names stay — that is a
  destination the user set, not their current location.
- MinimapView reads the live decision from the commerce
  store (MapTabView, its host, already provides it):
  region label + canvas-summary region part hidden under
  `@showloc=n`; selected-marker labels, marker a11y,
  marker list, nearest-marker summary, and waypoint row
  gated under `@shownames=n`.
- XCTest for the pure helper + gated row.

Display only: snapshot, marker ids, selection, waypoint
state, and teleport paths keep real names. iOS shell
wiring; nothing to mirror (Android @shownames/@showloc
hosts are their own gap). UNVERIFIED-ON-APPLE.

Remainder: showloc telemetry/SLURL surfaces, @tplure
offer surface, G-702-1, G-715-1, G-701-1 SellLand,
burst #1546, on-device.

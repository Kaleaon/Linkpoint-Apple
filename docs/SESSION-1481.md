# Session 1481 — @shownames/@showloc host consumption

`RlvaUiGateDecision.hideNames` / `hideLocation` (from
`canShowNames()` / `canShowLocation()`) had no host
consumers; the audit sheet was the only surface reading
either gate. RLVa semantics (secondlife_rlva reference):
`@shownames=n` anonymises avatar nametags, radar names,
and nearby-chat sender names; `@showloc=n` hides
region/parcel/coordinates in the telemetry bar, SLURL
copy actions, world map, and minimap.

## What landed

- `RlvaUiGateDecision.displayResidentName(_:store:)` —
  nil while `@shownames=n` or `@shownametags=n` is active
  and RLVa is enabled, the name otherwise.
- `RlvaUiGateDecision.displayLocationName(_:store:fallback:)`
  — the caller's fallback while `@showloc=n` is active or
  the name is missing/blank, the trimmed name otherwise.
  Display only; session/teleport state is untouched.
- Radar host (`RadarScreenView`): residents are
  anonymised at the source, so scope labels, the resident
  list, the VoiceOver spatial summary, and the resident
  action sheet all show the unresolved-name label while
  resident ids (pay/follow/profile by id) stay intact.
  Distance sorting is preserved (anonymisation maps after
  `RadarScreenModel.residents(from:)` sorts).
- Docked teleport panel: the current-region row reads
  through `displayLocationName`, so `@showloc=n` shows
  the localized unknown label instead of the region name.
  The panel gains the `CommerceInventoryStore` environment
  the other docked hosts already read.
- 1 XCTest: disabled-shows-all, enabled hides both,
  `@shownametags` alone keeps names hidden, lifting the
  locks restores display, blank/trimmed location names.

## Remainder

Nearby-chat sender anonymisation (with the `((OOC))`
exception), overhead 3D nametags, telemetry-bar and
SLURL-copy location hiding, and minimap location labels
are still unhosted; each needs its own surface audit so
no bypass (action sheet, profile, copy action) leaks the
hidden value. `@tplure` offer surface and SellLand remain
queued as before.

## Verification

swift_balance + Python replica; no trailing whitespace.
UNVERIFIED-ON-APPLE: no Xcode/macOS SDK/iOS simulator on
this Linux VM — radar/docked-panel rendering and
VoiceOver labels need a real Apple build.

# Session 1502 (iOS) — RegionHandoff host wiring

CI on s1501 head e17b9fc4: Lint 50268366451, Swift Lint &
Format 50268366394 and Appetize 50268367212 all FAILURE.
The Lint log names the remaining reachability break
exactly: unreachable count 35 over the 34 ceiling, sole
non-allowlisted file `Linkpoint/RegionHandoffPolicy.swift`
(the c735 policy landed without a host owner; the s1501
UI-sound wiring cleared that stack, not this one). The
ratchet forbids new allowlist entries, so this session
wires the file instead.

Audit: `TeleportFinish`/`CrossedRegion` appear only in
the policy and its tests — no shell arrival surface
exists yet, so no genuine feed can be connected without
inventing protocol behaviour. What can be wired honestly
is the owner the policy contract specifies:

- `TeleportStore` (reachable, @MainActor — the
  serialisation the policy assumes) holds the one
  per-session `RegionHandoffPolicy`, with read accessors
  for the active/in-flight destinations.
- Host entry points `recordRegionHandoffActiveDestination`,
  `submitRegionHandoff`, `completeRegionHandoff` and
  `clearRegionHandoffInFlight` forward to the policy;
  a `.started` decision carries the cancel-prior and
  report-outcome obligations in its documentation.
- New suppression reason `.noActiveSession`: submissions
  with no bound session (stale arrivals after logout)
  never start, and recording an active destination while
  logged out is ignored. The pure policy never emits it.
- `bindSession` and `resetForLogout` reset the policy, so
  stale tokens can neither resurrect an active
  destination nor clear a newer slot (completions are
  still forwarded; the reset generation disarms them).

Naming the policy types from `TeleportStore` returns
`RegionHandoffPolicy.swift` to LinkpointApp's reachable
set: unreachable 35 -> 34, matching the allowlist count
and ceiling with no allowlist change. The next Lint run
is the verdict; it is not claimed here.

Still owed: feeding real EventQueue/UDP arrivals from
linkpoint-base (cancelling the superseded attempt,
single-use seedCapability handling), per-event UiSound
call sites via `playEffect`, on-device proof.
UNVERIFIED-ON-APPLE.

# Session 1577 — guardrails green again

CI audit: 7290cd60 (s1576) Lint workflows and guardrails failed;
07805f4c (mirror c780) guardrails failed earlier in the job, so
both causes were live at head. Swift Lint failure is pre-existing.
Simulator at 7290cd60: 11 unique assertion failures remain
(AccessibleTextField audit, Filament refraction/PBR, sound x2,
Sculpt 72v64, MCP sheet, SpatialAudio x2, teleport sync-wait).

Two guardrail causes fixed:

1. Policy reachability: `SamePositionBearingPolicy.showsBearing`
   (c780) had no live non-policy caller — unwired count 1875 over
   the 1874 ceiling. It was a redundant wrapper over
   `knownBearingDegrees(...) != nil`, so it is deleted rather
   than fake-wired; its two test assertions now pin
   `knownBearingDegrees` directly (same-position nil already
   asserted; tiny south offset not-nil).

2. Source-scraping ratchet: s1576's wiring audits pushed three
   files over their ceilings (ParcelAudioAndLiveGateways 36>35,
   WorldMapGridSearchTeleport 52>50, WorldToolsAndMuteList
   32>29). Reduced by removing redundancy, not by raising
   ceilings:
   - ParcelAudio: dropped the yaw/roll `poser_slider_*`
     substring checks (pitch remains the representative);
     count 34, ceiling lowered 35 -> 34.
   - WorldMap: dropped five `rowSubtitle` hasPrefix/contains
     checks that were fully redundant beside the exact-equality
     subtitle assertions in the same test; count 47, ceiling
     lowered 50 -> 47.
   - WorldTools: three `parcelAdminStatusMessage.contains(
     "not supported")` checks replaced with exact-equality
     pins of the production messages (property / access-list /
     object-return variants); count 29, back at ceiling.

Verified locally with the repo checker's own
`analyze_swift_file`: 34 / 47 / 29, matching the allowlist.
swift_balance clean on edited files (WorldMap file-level
imbalance pre-existing; removed lines individually balanced).
UNVERIFIED-ON-APPLE: no Xcode in this sandbox; CI is the proof.

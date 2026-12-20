# Session 1625 — simulator emit-module fix + baseline ratchet

CI verdicts: c3a609af strict 589 (wrapArguments 542, indent 47), guardrails
unreachable-file error gone (SoundRadar wiring took it 18 -> 17) but unwired
policy symbols 1903 > 1874 (29 not in baseline: ChatLog keys 3, EndpointSecurity
2, LandExperiences 13, MapSearchTeleport 1, LibraryOutfitCopy 3,
SoundRadarTracker constants 7) and one stale baseline entry. 41b6d56e simulator
failed emit-module: SlashCommandNoticePolicyTests.swift:4 no such module
'Linkpoint'; macOS/device still in progress at audit, visionOS infra.

Changes:

- SlashCommandNoticePolicyTests: conditional LinkpointCore/Linkpoint import,
  the pattern s1623 applied to ChatLog/LandExperiences tests. A scan of all
  381 test files importing Linkpoint found this was the sole unconditional
  import (380 conditional), so no sibling failure is queued behind it.
- policy-reachability-baseline.json: removed stale
  LoginDraftRestorePolicy.currentDraft (now wired), advancing the ratchet:
  allowlisted unwired symbols 1875 -> 1874, at the ceiling. The 29 new
  unwired symbols above remain queued for real wiring; ceiling not raised,
  no fake callers.

UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode; disk below floor, in-memory
only). Simulator verdict on this commit is the proof for the import fix.

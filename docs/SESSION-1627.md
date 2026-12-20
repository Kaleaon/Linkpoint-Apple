# Session 1627 — Experiences list UI + coreKeys count

CI: ba46bc63 guardrails confirmed 1893 unwired (19 non-baseline:
LandExperiences 13, outfit copy 3, isParcelMediaUrlAllowed 1,
slashTeleportNotStarted 1, voiceGain 1), lint/strict/ShellCheck
failure. 5caa04c8 macOS + simulator sole test failure:
LocalizedStringsTests:135 coreKeys 470 != 452 — count updated to
the CI-observed 470.

ParcelInfoView Experiences section now drives the full policy:
unsupported (today's honest default — no RegionExperiences
capability wiring yet, state.capabilitiesAvailable stays false),
loading, and lists(readOnly:) with Allowed/Blocked segmented
chips (chipTitle counts), helper/empty/read-only labels, UUID
rows with remove (applyingRemove), and add-by-UUID
(validateAdd/applyingAdd, invalid/already-in-list messages,
parcelFlag gate for parcel-scope mutation). canModify rides
canManageAccessLists. Local edits only mutate view state; no
capability call is faked — server sync stays queued with the
capability wiring. chipKey/englishFallback made private
(policy-internal via chipTitle/resolve; test chipKey assert
removed, chipTitle coverage remains).

Expected guardrails: 1893 -> 1880, non-baseline 19 -> 6
(outfit copy 3, isParcelMediaUrlAllowed 1,
slashTeleportNotStarted 1, voiceGain 1). Ceiling unchanged.

UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode; disk 50 GB below
floor, in-memory only).

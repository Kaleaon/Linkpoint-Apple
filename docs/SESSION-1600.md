# Session 1600 - Torso cognate allowlist

CI audit: b4a4c629 device + macOS failed only on
TypingPeerExpiryPolicyTests:2 bare LinkpointCore import
(fixed by s1599 fd97cbca canImport guards), guardrails +
ShellCheck on the unwired landmarkFallbackNameKey ratchet
1875>1874 (deleted in s1599), visionOS unknown platform
visionossimulator infra, simulator still running at audit.
fd97cbca: ShellCheck SUCCESS, Swift Lint FAILURE
pre-existing, main CI not yet started at audit. 7fac71a8
(mirror c790): Swift Lint FAILURE pre-existing, ShellCheck
FAILURE - localization lint, 2 errors:
shell.shape_studio.category_torso es + it unallowlisted
English passthrough. Torso is the legitimate es/it cognate
(Android allowlisted the same pair in 037a55b8); the c790
iOS leg carried the values but not the allowlist entries.

Landed: shell.shape_studio.category_torso added to the es
and it perLocale lists in
scripts/localization-passthrough-allowlist.json, sorted
position, no other change. Replica: JSON parses, every
list sorted, key present in es+it only.
UNVERIFIED-ON-APPLE (no Xcode).

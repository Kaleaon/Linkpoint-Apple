# Mirror cycle 1068 (iOS)

Origin audit: Apple c9c7f7dc..ab3ba5ce is s1959 alone
(participant/roster nil-UUID identifiers, verified-already
here, not re-landed). CI ab3ba5ce: all three workflows
completed/failure (standing).

Android 72cbb7ec..ae1678ac is one commit (semantic-token
guardrail sites): metadataLineHeight in the AR sheet,
borderStroke(enforceContrast = false) for the exact Pip-Boy
chat-row token, currentEffectiveFontScale() at two font-scale
reads, and the Stargate chevron strip `.height(10.dp)` ->
`.heightIn(min = 10.dp)`. Taken: the strip change, the queued
"stargate strip exact 10" item. The other three sites remain
owed as separate chunks (metadata line height, effective
font scale, exact-token border stroke).

Landed: StargateChevronStripHeightPolicy in
ShellChromePanelPolicy.swift -- 10 pt is a floor, never an
exact clamp; intrinsic content taller than the floor (larger
type) grows the strip, garbage/nil intrinsic resolves to the
floor. Host wiring owed: apply `frame(minHeight:)` (never
`frame(height: 10)`) where the iOS telemetry strip renders;
the strip is decorative, the readout carries the label, so
no 44 pt touch floor applies to the strip itself.

UNVERIFIED-ON-APPLE (no Xcode here).

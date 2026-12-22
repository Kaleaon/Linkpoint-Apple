# Mirror cycle 913 (iOS) -- GridCapability inputs feed

Apple 620d189c..9cee2750 is s1758 alone
(GridCapabilityProfile session wiring, iOS-origin,
verified-already, not duplicated). Android
fe5ce666..d69a4b86 ahead2 is WorldScreen extraction
+ compile fix only, no iOS contract; head has since
churned to bc8a8986 (Stitch merges/extractions),
queued behind, none faked.

Advanced the queued s1758 gap: seed URL,
OpenSimExtras, and SimulatorFeatures stayed at empty
defaults, so export/BakesOnMesh/PBR-off could never
light up. SessionLifecycleStore now holds
gridSeedCapabilityUrl / gridOpenSimExtras /
gridSimulatorFeatureBooleans (plus an extras-present
marker feeding GridPlatform.detect, so a custom
grid reporting OpenSimExtras detects .opensim),
applied via applyGridCapabilityInputs with partial
semantics: nil leaves a field untouched, an explicit
empty value clears it -- seed, extras, and features
arrive from different session stages and must not
clobber each other. The live gridCapabilityProfile
feeds all three; resetForLogout clears them with
the capabilities, so no grid's inputs leak into the
next login. Feature booleans stay Boolean-only per
s1753 (no string coercion); extras stay isolated to
.opensim in the profile itself.

Honest gap: no producer calls
applyGridCapabilityInputs yet -- the seed fetch /
SimulatorFeatures parse in the session bridge is
the owed wiring, disclosed, not faked. iOS
parameters: single-window store state, no UI change.

4 XCTest. UNVERIFIED-ON-APPLE (no Xcode here).
Catch-up: producer wiring for grid inputs,
local-preview surface, typed core-failure mappers,
Pip-Boy own cycle, on-device. Mirror: mac
GridCapability session wiring + inputs feed owed at
gate.

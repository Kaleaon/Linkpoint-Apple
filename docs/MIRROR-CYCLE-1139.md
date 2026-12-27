# Mirror cycle 1139 (iOS) — bevel preview-card host

Apple 92744d3e..3f059b3a is iOS origin (cc8bf70e
bevel policy, 3f059b3a phone sheets; s2056 c98746c2
phone-sheet close host landed after) and Android
7d6bc1e3..5b892cde is a robolectric qualifier fix
with no iOS contract, so this leg advances the
queued bevel preview-card host instead of
duplicating origin work.

LiveDesignPreviewCard now consumes the s2054
SkeuomorphBevelEnabledPolicy.previewCardBevel via
previewCardBevelPlan(layout:): chrome resolved by
layout key, only skeuomorph tactile bevels (raised,
rimless, cornerMedium), elevation 2 when non-sharp
else 0 (Android 348f248f gates cardElevation to
skeuomorph/stargate/cyberpunk; stargate/cyberpunk
shadow elevation remains owed and is not claimed
here). The card draws the bevel sheen/arc overlay
with the s2054 palette alphas verbatim (enabled,
raised, palette light/dark) and a shadow at the
plan elevation; other chromes render unchanged.
The overlay is decorative: no hit testing, hidden
from VoiceOver, touch geometry and safe areas
untouched.

UNVERIFIED-ON-APPLE (no Xcode on this host).
Catch-up: bevel five forwarding-site hosts, tonal
direct-border hosts, remaining phone-sheet surface
adoption, stargate/cyberpunk preview elevation,
mac bevel seam owed at the gate, staged-only.

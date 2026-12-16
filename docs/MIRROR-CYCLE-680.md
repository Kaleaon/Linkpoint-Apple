# Mirror cycle 680 (iOS)

Origin: Apple d755a055..f4762078 (20 commits) is genuine
and already on iOS — parcel verbs + ExtEnvironment LLSD
client (PR #226), directory discovery + on-demand
inspector hydration (PR #228), hybrid HRTFHQ/software
binaural world-sound engine (PR #245), Dependabot action
bumps. Nothing to re-land here; other shells mirror it.

Android 124577fc..07351bd1 (57 commits, PRs #1120-#1207
burst). Bounded slice taken: 285b678f (PR #1200) restricts
saved-outfit item removal to ASSET_LINK entries. The iOS
policy from cycle 678 still offered removal
unconditionally, so removing a non-link original placed
directly in an outfit folder would delete the asset
itself. Rest of the burst (renderer/materials/GLES,
device-tier propagation, phototools caps, group roster
moderation #1197, outfit-swap serialization #1194, RLVA
HUD child prims #1193, HUD shared-media tap #1169, CI)
stays queued; G-679-1 CI/Appetize verdicts, G-678-1
outfit touch UI, G-677-1 share entries and Places remain
catch-up.

iOS translation (touch, single-window): in the existing
`OutfitActionPolicy` (no new files),
`canRemoveFromOutfit` now requires the raw item to be
AT_LINK (24), never the resolved target, and
`SavedOutfitItemActionState.hasOverflowActions`
(canAdd || canWearReplace || isWorn ||
canRemoveFromOutfit) gates the future context-menu /
overflow presentation so a verb-less original offers no
empty menu. Tests mirror Android cases 10/11 plus the
link-entry positive. No UI consumer exists yet (G-678-1),
so no view changes.

Catch-up: G-680-1 CI/Appetize verdicts on this landing;
G-678-1 expanded-outfit touch UI must bind
hasOverflowActions + link-only removal; G-679-1,
G-677-1, Places drawer, Xcode/on-device proof.

UNVERIFIED-ON-APPLE (no Xcode on this VM).

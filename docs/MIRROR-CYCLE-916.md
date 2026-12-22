# Mirror cycle 916 (iOS): studio-plan typed failures

Android 33fe569b..89544f1b audited: ahead 44, Metro/Stitch
adaptive-grid and book-rail merges plus compile fixes; no
bounded iOS contract. Advanced the queued parity item:
studio-plan half of Android ddbbe67c typed core failures
(s1762 landed the terrain half and named this owed).

Landed: 14 world_build_rez_studio_plan_* keys x11 verbatim
from Android strings_world.xml @89544f1b (3 plurals with
their per-locale quantities as xcstrings variations),
typed L10n.World.buildRezStudioPlan* + allKeys,
StudioPlanParseFailure / StudioPlanRezInterruption /
StudioPlanRezFailure mirroring Android case-for-case, and
StudioPlanFailureLabels with mapper-argument parity
(plural quantity args: primCount / totalPrims /
rezzedCount) and per-field English degradation.

Owed: Rez Studio Plan wizard caller wiring, count-aware
plural variation selection in resolve(), estate terrain
caller wiring, base seed/features producer +
GridCapability token call sites, on-device proof.

UNVERIFIED-ON-APPLE (no Xcode here).

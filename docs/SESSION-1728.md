# Session 1728 (iOS) - Grief Guard detail i18n

Lands the s1727 staged seam (staged under the mirror
c889 lock; c889 landed thermal summaries instead, so
nothing here duplicates it). Android 00d6df02 (PR
#2614) localized the Grief Guard incident detail line:
typed GriefGuardIncidentDetail (ParticleFlood /
SoundSpam / AvatarCrasherArc / AvatarAttachmentBurst)
through 5 plurals + 1 window-seconds string x11
locales, HUD banner + incident card.

Catalog world_grief_guard_detail_* 6 keys x11 verbatim
Android @00d6df02 (6213->6219, pre-existing unchanged,
156 values). Specifiers move to AppLocalization.plural
order: the count selects the CLDR category as argument
1 and locale-grouped numbers ride as stringArguments
(%2$@/%3$@), preserving Android's grouped rendering;
window-seconds uses the {seconds} placeholder. Typed
L10n.World.griefGuardDetail* + allKeys.

GriefGuardDetailLabels (OverlayAlertAccessibilityPolicy
.swift) renders each detail with per-field English
degradation (blank/raw-key/leftover-specifier), budget
only when positive, signed burst delta LTR-isolated,
negatives clamped. iOS has no GriefGuard surface yet
(code search GriefGuard / grief_guard = 0 at
84ee77f7) — seam only, no caller claimed; the
coordinator + HUD banner / incident list wiring is a
separate, larger chunk. 7 XCTest.

CI at 84ee77f7: Lint, Swift Lint, Appetize all
completed/failure (standing). Android 3b1279c4..
3521e217 (+141, Stitch merges) not audited for a new
contract this session; grief-guard was the queued
chunk. UNVERIFIED-ON-APPLE (no Xcode here).

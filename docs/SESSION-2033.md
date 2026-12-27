# Session 2033 (iOS) - RLVa targeted restrictions never collide with exceptions

Android origin: 2850d7a6 (Enforce RLVa IM rules across
core, host, and UI), specifically RlvaRestrictionStore
separating restrictions from per-option exceptions and
RlvaEngine.canPerformExceptable. Apple head 72412fd5
(c1122) kept one shared set per object: @sendim:<uuid>=n
inserted the same key as @sendim:<uuid>=add, so a targeted
block read back as an exception and canSendIm(target)
ignored it entirely (bare-key check only).

Landed in Linkpoint/RlvaSharedFolderPolicy.swift with
XCTest in LinkpointTests/RlvaSharedFolderPolicyTests.swift:

- exceptionsByObject map: per-option =add/=rem route
  there; =n/=y and bare =add/=rem stay restrictions.
- hasException reads the exceptions map only;
  hasUuidException added (Android parity).
- canPerformExceptable: targeted =n blocks that target
  outright, bare lock blocks all but =add exceptions,
  nil target probes the bare lock. canSendIm,
  canReceiveIm, canAcceptTeleportLure route through it;
  canShare/canShareWithAnyResident added.
- canTouchHud: targeted @touchhud:<uuid>=n blocks that
  HUD even with no bare lock.
- @clear (bare and matching), releaseObject, clearAll
  drop exceptions alongside restrictions.

Hosts owed: RlvaImGate Linden-staff exemption +
group/conference sender-vs-session verdict, composer
guard draft preservation, SessionNoticeReason
RlvaImRestricted l10n, wearable tint ec6e03d8,
self-update cancellable 8041a326 (iOS translation),
Groups shell host, on-device.

UNVERIFIED-ON-APPLE (no Xcode here; replica + balance
checks only, CI/Appetize pending).

# Mirror cycle 1122 (iOS): RLVa fail-closed trust policy

Android origin: 1c7f455b (fail-closed CUSTOM RLVa trust
policy and non-owner clamping) in the 05d36a50..4016262a
delta. Apple head 505bf427 (s2032) had no RlvaTrustPolicy,
allowNonOwner, or furniture-safe set (grep-verified), so
this is a genuine mirror, not a duplicate of s2031/s2032
or c1121 Groups nav.

Landed policy half, appended to
Linkpoint/RlvaSharedFolderPolicy.swift with XCTest in
LinkpointTests/RlvaSharedFolderPolicyTests.swift:

- RlvaCommandCategory (6) + RlvaTrustPreset (4), key
  parsing case-insensitive, unknown preset fails closed
  to STRICT_OWNER_ONLY.
- Presets: furniture-safe = movement/sit only with
  non-owner access; roleplay relay excludes outfit/
  inventory; strict/custom allow all categories for
  authorized owners, no non-owner access.
- Owner-aware isCategoryAllowed: non-owners clamp to
  furniture-safe categories even when all categories are
  enabled and the non-owner flag is set.
- withCategoryAllowed: any manual edit becomes CUSTOM
  and clears allowNonOwnerSafeCategories.
- isPolicyExemptCommand: @clear/@version/@versionnew/
  @versionnum/@getstatus and =y/=rem releases exempt;
  @getstatusall exempt only for authorized owners.
- Persisted pipe format decode fail-closed: the
  non-owner flag survives only for FURNITURE_SAFE;
  garbage/short forms fall back to preset shapes.

iOS parameters: touch Safety sheet toggles call
withCategoryAllowed; persistence is the pipe string in
UserDefaults (grid-scoped key host owed); the session
host must supply ownerAuthorized from its owner check
before dispatch and audit blocked commands. No macOS
code, no copy of Android UI.

Hosts owed: Safety sheet wiring + l10n, grid-scoped
persistence host, session dispatch gate + audit log,
wearable tint ec6e03d8, RLVa IM rules 2850d7a6,
self-update cancellable 8041a326 (iOS translation),
Groups shell host, on-device.

UNVERIFIED-ON-APPLE (no Xcode here; replica + balance
checks only, CI/Appetize pending).

# Mirror cycle 564 — iOS leg

Target: Android PR #538 merge `8e18e321` "Add unified EEP
Settings fetcher, inventory actions, and My Environments
picker", mirrored at contract/policy level in iOS
parameters (touch, single-window sheet, safe areas, iOS
lifecycle/entitlements; translation, never a copy of the
Android or macOS shell). Repo: Kaleaon/Linkpoint-Apple
only.

## Landed

- `Linkpoint/EepSettingsPolicy.swift` — AssetType 56
  contract: inventory collection (link-unwrapped effective
  type, trash excluded by default, name/description search
  across item and link-resolved fields, deterministic sort,
  active marking, usable-asset check), kind inference
  (cached parse, else II_FLAGS subtype 0 sky / 1 water /
  2 day cycle), picker filters All/Sky/Water/Day Cycle,
  ViewerAsset fetch plan (`settings_id` query, Accept
  application/llsd+xml, 30s, `settings/<uuid>` cache key,
  2 MiB / 4-concurrent defaults), parse classification
  (typed sky/water/day-cycle, envelope unwrap, key
  inference, day length/offset), apply decision (sky keeps
  water, water keeps sky, day cycle installs local;
  parcel/region need connection + confirmation), inventory
  sheet action catalogue (apply local / apply parcel /
  open in EEP editor / use shared), single-flight picker
  load state with generation token, iOS sheet parameters
  (44pt targets, medium/large detents, search visible
  above keyboard).
- `LinkpointTests/EepSettingsPolicyTests.swift` — 14 XCTest.
- pbxproj C564 entries; reachability allowlist entry.

## Origin defects not copied

1. Unknown II_FLAGS subtype (3–255) silently labelled Sky
   in `inferSettingsKind` — here unknown kind, All-filter
   only.
2. `applySettingsAssetToGrid` had no RLVa check and the
   inventory parcel row was not disabled under RLVa — here
   RLVa is checked before and after fetch for every target
   and every environment action disables under lock.
3. Sky/water payloads carrying only `type`+`name` passed
   parsing and were fabricated from defaults — here
   `noParameters` invalid.
4. Present-but-invalid `day_length`/`day_offset` silently
   fell back to defaults; untrimmed names kept — here
   invalid timing is rejected, offset normalized into the
   day, names trimmed with fallback.
5. Fetcher concurrency/cache-byte config and the capability
   URL were unvalidated — here clamped config, https (or
   loopback http for local OpenSim), no userinfo/fragment,
   existing `settings_id` replaced not duplicated.
6. Day-cycle cache estimate counted frames only — tracks
   counted too. Picker sort had no tiebreak — item-id
   tiebreak added. Parcel local id unvalidated — must be
   positive.

## Verification

swift_balance ([], 0) on both Swift files via vectors.py
import; python replica of the numeric vectors PASS.
UNVERIFIED-ON-APPLE: no Xcode on this VM, XCTest not
executed.

## Catch-ups

- G-564-1 live wiring: base ViewerAsset fetch + LLSD parse
  dispatch, My Environments SwiftUI sheet (search, filter
  chips, rows, loading/error/empty states, VoiceOver),
  inventory sheet actions + parcel confirmation, EEP
  editor entry, localized strings, RLVa state plumbing.
- G-564-2 Xcode/Appetize verdict and on-device check.

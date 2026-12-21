# Session 1718 - AO/worn/cache labels i18n

Mirrored Android 8477cc33 (5 keys x11 locales verbatim,
catalog 6150 -> 6155, pre-existing entries unchanged
asserted, %1$s -> %1$@ / %2$d -> %2$lld):

- `world_ao_subtitle_no_override` wired into the AO
  live subtitle's no-override branch in the in-app
  locale (AoSubtitleLabels, English degradation;
  slot short labels stay English as on Android).
- `outfits_worn_required_body_part` / `outfits_worn_layer`
  as WornWearableSubtitleLabels mirroring Android's
  when-order. The iOS worn row has no layer index yet
  (slot label + Required chip + required-body-part
  note), so no production caller is claimed.
- `settings_cache_switch_root_target_external/internal`
  as CacheSwitchRootTargetLabels. iOS has no external
  storage (D75.3) and no switch-root confirmation, so
  no production caller is claimed.

Typed keys in L10n.World / Shell.Outfits / Shell.Cache
with allKeys. 5 XCTest. UNVERIFIED-ON-APPLE.

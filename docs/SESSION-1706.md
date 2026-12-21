# Session 1706 - inventory asset type label i18n

CI e8fabc3b + a25a578a: Lint, Swift Lint, and
Appetize all completed/failure. Android
1bc7f74f..298fbfb2: f1e04ced localizes inventory
asset type labels, 13ffcfd4 escapes French grid
splash apostrophes (Android resource syntax, no iOS
change), 298fbfb2 is CI/spotless fixes.

Mirrored f1e04ced: catalog inventory_asset_type_*
(link, folder_link, item_with_code, link_suffix)
verbatim Android x11 with iOS placeholders, typed
L10n.Shell.InventoryAssetType + allKeys, and
AssetTypeLabels gains link/folder-link fields plus
inventoryLabel(for:) / linkLabel(effectiveAssetType:)
reusing the c871 notecard_asset_type_* labels.
English follows Android's localized path (Calling
Card / Body Part capitalization, Folder and Material
now labeled, unknown types Item (code)); the
locale-free InventoryActionLogic.assetTypeLabel
stays English for search matching, as on Android.
Wired in-app locale at the InventoryView asset chip
fallback, item row subtitle and accessibility label,
action-sheet meta line, and give sheet type line.
AT_LINK effective-type unwrapping at those iOS sites
and Build Studio / media preview surfaces remain
queued, disclosed not faked.

UNVERIFIED-ON-APPLE (no Xcode here).

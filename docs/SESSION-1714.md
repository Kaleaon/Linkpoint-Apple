# Session 1714 - object-buy contents type label i18n

CI ab8c84b7: Lint + Swift Lint completed/failure,
Appetize in progress at session start; 40d0c5ad all
three completed/failure (known class). Android
ea78f864..08c40446 (42 commits) is CI gates, merges,
typography/divider/HUD token migrations, telemetry,
map tiles, AnimDecoder, SoundScene, strict-HTTPS
custom grids, MCP navigation, and two asset-type
i18n commits. Apple unchanged ab8c84b7 at start.

Mirrored 696cd704: the object-buy sheet contents row
displayed ShoppingTaskItem.typeLabel (hardcoded
English from InventoryActionLogic.assetTypeLabel) as
the icon accessibility label and in the visible
subtitle in every locale. ShoppingTaskItem now
resolves localizedTypeLabel through the existing
AssetTypeLabels.inventoryLabel (notecard_asset_type_*
/ inventory_asset_type_* x11, unknown codes keep
their code number, exactly Android's
assetTypeLabel(assetType, context)), subtitle takes
the labels (English default), and the buy row binds
AssetTypeLabels.localized(in: locale). The same
English leak in the contents-actions row
(itemRowLabel + editor fallback entity) binds the
same resolver. Stored typeLabel stays for search
filtering, as on Android.

English note: folder/link/folder-link/material and
script type 11 now read Folder/Link/Folder link/
Material/Script instead of Item (code), matching
Android's localized resolver; calling-card/body-part
capitalization follows the catalog English.

Queued: saved-outfit contents label 32ea6a35,
strict-HTTPS custom grids 5109da6d, AT_LINK unwrap,
ARC production caller, Chat Intelligence, tombstones,
MCP full-control/dialog-popup, AO/map-More, on-device.

UNVERIFIED-ON-APPLE (Linux VM, no Xcode).

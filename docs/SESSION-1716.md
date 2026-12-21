# Session 1716 (iOS) - contents picker type label i18n

CI: d7954ddb and 5cc39063 Lint + Swift Lint + Appetize
all completed/failure; mirror c879 landed 05abd577
(HIDE_HEAD_ONLY) on d7954ddb, Lint failure, Swift Lint
and Appetize queued at session start. Android
db7c5a3c..a2c1eae9 (31: TrustedGridDomains, macro-
benchmark/Roborazzi/side-pane/OpenSim-nightly merges,
CI protection) - the one i18n contract is 0abc81d8
Build Studio task-item type labels.

That contract is verified-already on the iOS contents
tab: subtitle and icon accessibility label resolve
ShoppingTaskItem.localizedTypeLabel in the in-app
locale (s1714), script reading Script. The remaining
raw site was the add-to-object inventory picker
(ContentsInventoryItemPickerSheet), whose row subtitle
rendered English-only
InventoryActionLogic.assetTypeLabel and whose icon had
no accessibility label. Rows now resolve
ContentsInventoryPickerLabels.typeLabel with
AssetTypeLabels.localized(in: locale) for both the
subtitle and the icon accessibility label - same
notecard_asset_type_* / inventory_asset_type_* catalog
x11, no new keys. Stored English typeLabel stays for
search. 2 XCTest. UNVERIFIED-ON-APPLE (no Xcode).

Queued: map-item wire-code audit, saved-outfit
contents 32ea6a35, strict-HTTPS 5109da6d /
TrustedGridDomains dfcf3b2c, AT_LINK unwrap, ARC
caller, Chat Intelligence, tombstones, MCP
full-control, AO/map-More, on-device.

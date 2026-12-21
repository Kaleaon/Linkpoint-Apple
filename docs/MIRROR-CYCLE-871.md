# Mirror cycle 871 (iOS) - asset type label i18n

Android 1aa3f431..1bc7f74f: 63aac986 localizes the
inventory-offer asset-type label and 1bc7f74f the
group-notice attachment type label, both via
NotecardReaderLogic.typeLabelResForAssetType
(notecard_asset_type_*). Apple e797bc24..a25a578a is
session 1705 (grid splash); CI a25a578a Lint + Swift
Lint + Appetize all completed/failure.

Mirrored: notecard_asset_type_* 16 keys verbatim
Android x11 (catalog 6074 -> 6090, pre-existing
unchanged), typed L10n.Shell.NotecardAssetType +
allKeys, AssetTypeLabels in GroupChat.swift (English
byte-identical to assetTypeLabel(for:), Android
11 -> Script included, per-field degradation), 3
XCTest. Wired in-app locale at the group-notice
summary chip, the notice attachment block, and the
pending inventory-offer body. Model-layer
assetTypeLabel(for:) callers without a locale
(announcement, composer, notecard embedded items)
stay English, queued.

UNVERIFIED-ON-APPLE (no Xcode here).

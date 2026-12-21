# Session 1707 - offer notification asset type i18n

CI f9068c97 + e8fabc3b Lint + Swift Lint + Appetize
all completed/failure. Android 298fbfb2..6e11f494
(five): 5f1807bd inventory-offer asset type in
background notifications, eadcda59 preset-count
plurals, 4a526899/b08ce6ea passthrough translations,
6e11f494 MapInspectorSubtitle test seam.

Mirrored 5f1807bd: Android stopped interpolating the
core model's hardcoded English assetTypeLabel into
the localized notif_offer_inventory template,
resolving the asset-type code through
notecard_asset_type_* instead. The iOS twin was the
notification-center offer body: both
recordBusyAutoDeclinedInventory and
syncLiveOffersAndDialogsToNotifications passed
assetTypeLabel(for:) (English) into offerRecord, so
the persisted body read "Object: ..." in every
locale even though the in-app offer sheet already
binds AssetTypeLabels (mirror c871). Both sites now
resolve AssetTypeLabels.localized(in:
notificationLocale).label(for:), reusing the
notecard_asset_type_* catalog x11 landed in c871 --
no new keys. SocialChatStore.notificationLocale
defaults to .current (the file's locale-parameter
precedent) and LinkpointApp keeps it on the in-app
appLocale (initial + live language switch), matching
Android's fromContext app-locale resolution. English
output is byte-identical (AssetTypeLabels English
defaults reproduce assetTypeLabel(for:), plus
Android's 11 -> Script). The rest of the offer
record (title, Item fallback, fee line) stays
English -- no iOS catalog keys for it yet, disclosed
not invented. Preset-count plurals eadcda59 queued.

UNVERIFIED-ON-APPLE (no Xcode here).

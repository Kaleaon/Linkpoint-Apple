# Session 1710 (iOS) - parcel flag + ban/allowed i18n

Mirror Android ced67ac7 (localized parcel rights flag
labels and ban feedback). Android head unchanged at
7036f94b this session; Apple CI ae142f84 and 47d362f7
Lint + Swift Lint + Appetize all completed/failure.

Catalog: world_parcel_flag_* (14) and
settings_parcel_admin_{ban_requested,ban_requested_named,
allowed_requested_named} added verbatim from Android
@ced67ac7 in all 11 locales (%1$s -> %1$@), extracted
programmatically; 6094 -> 6111 keys, pre-existing
entries unchanged (asserted). Typed keys:
L10n.World.parcelFlag* and L10n.Parcel.admin*Requested*,
both in allKeys.

ParcelFlagLabels (ParcelInfoModel.swift) maps the 14
Android flag bits to those keys with English degradation;
unknown bits return nil. The six editable flag toggles in
ParcelInfoView now resolve in the in-app locale (English
now matches Android wording, e.g. Allow Flying /
Enable Parcel Voice / Allow Anyone to Build), and the
read-only flag list uses flagLabels(locale:), which
localizes the 14 known bits and keeps the existing
English labels for the rest (For Sale, Show in Search,
deny bits, ...). The locale-free flagLabels is unchanged
for existing callers/tests. The other eight Android flag
toggles have no iOS editable surface yet; their labels
are catalog/seam-ready, not invented UI.

ParcelAccessRequestLabels mirrors the ban/allowed
feedback: named ban, unnamed ban, and named allowed
resolve the Android strings in the in-app locale and
wire into ParcelAccessListSheetView.addEntry success
(name/tab captured before the async update). Android
has no unnamed-allowed string, so that case keeps the
existing generic parcelUpdatedList message.

UNVERIFIED-ON-APPLE: Linux sandbox, no Xcode; verified
by catalog assertions, swift_balance, and replica checks
in heads.py. On-device proof still owed.

# Mirror cycle 1134 (iOS): picker fetch host + banner + catalog

Origin b9e17dc8..edb37594 (s2049 RLVa @showinv=n gesture
lock) verified intact, not duplicated. Queued parity
taken: the s2047 InventoryPickerFetchState (Android
dbf052c3) had no host -- InventorySharePickerSheetView
discarded fetch errors (`{ _ in }`), showed no loading
or error state, and the fallback key
inventory_share_picker_folder_load_failed was absent
from Localizable.xcstrings, so a failed folder load was
silent.

Landed: fetch state is @Observable (Android
mutableStateOf equivalent); the share picker sheet owns
it, routes every folder fetch (initial, refresh, retry,
subtree verification) through runFetch with a throwing
continuation, renders the classified error banner with
a 44pt common.retry control and a loading row, disables
toolbar refresh while loading, and resolves the banner
key through the Environment locale. Catalog entry added
with all 11 locales (en copy verbatim Android: "Could
not load folder contents. Try again."). Raw error text
never reaches the banner -- only the classified key.

UNVERIFIED-ON-APPLE (no Xcode on this host). Asset
picker sheet host adoption remains catch-up.

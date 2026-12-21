# Session 1672 — declutter bar-gating audit + parcel HUD

CI: 6c31f349 runs pending; d002ea1f cancelled/
superseded, ShellCheck in progress at audit.
Android 022c3a0e..e2997c0d: cd66523e camera-capture
decode-failure i18n (no iOS camera-texture capture
surface exists — upload_camera keys absent, not
copied as dead catalog) and e2997c0d declutter
slices 4+9+12 (side pane opt-in, More SYSTEM and
Settings panels collapsed by default; side-pane
show/hide strings queued for the iOS split surface).

Took queued declutter slices 1+2a (Android
256256ab, #2444). Audit: iOS has no permanent
parcel-music bar and no chat voice bar — the parcel
HUD chip already hides with no validated stream,
and voice join lives on the header voice status
(SplitCockpitHeaderPolicy), so slice 2a needs no
iOS bar to gate. Remaining slice-1 gap: Android
surfaces error / metered-held streams for recovery
even when nothing plays; iOS hid failed, blocked,
awaiting-consent, and focus-paused states whenever
no validated stream URL was present. Normal-HUD
presentation now surfaces those attention states;
idle/stopped with no stream stay hidden, and zen
(activeStreamOnly) still only breaks through for
playing/loading, as before. No new symbols.

UNVERIFIED-ON-APPLE (no Xcode): swift_balance via
vectors.py import, anchor counts. CI verdict owed.

Next: CI verdicts 6c31f349/this commit; Android
delta since e2997c0d; declutter slices 4/9/12 iOS
translation (side-pane toggle labels 2x11, More
SYSTEM collapsed, Settings default-collapsed),
typed core reasons 8689bc4b, QuickTouch dispatch
wiring, upload defaults caller locale, minimap
halos, catalog unsorted cleanup, on-device.

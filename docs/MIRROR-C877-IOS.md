# Mirror cycle 877 (iOS) - parcel-media host wiring

Apple 1d482220..0f1a0e56 is session 1712 alone
(WorldViewport sale/buy labels i18n): iOS-origin
contract out, nothing to mirror in. Android
25c1f4dd..bafe9bad is test-only; bafe9bad..fc4e9a8d
is CI/merge plus the typography-token migration,
already guarded on iOS by UiFontScale and
scripts/check-theme-typography.py.

Advanced queued parity instead: the c876
ParcelMediaFeedbackLabels seam (world_screen_parcel_
media_* x11, Android 75c0d54c) had no production
caller. ParcelInfoView's Safari empty-URL path now
binds it in the in-app locale: a named parcel renders
the no-media-on template with the parcel label
verbatim, a blank/missing label renders
none-available. Blocked/deny reasons stay verbatim
detail, unchanged. Toggle/opening/playing/stopped
feedback still needs a WorldScreen-style toggle
emitter on iOS; not faked here.

iOS parameters: touch single-window sheet, safe-area
host, VoiceOver error notice unchanged
(parcel_media_error_notice), strict-lifecycle safe
(pure lookup, nothing persisted). Never copied from
macOS. UNVERIFIED-ON-APPLE (no Xcode here).

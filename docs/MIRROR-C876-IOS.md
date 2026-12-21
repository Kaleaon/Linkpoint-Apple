# Mirror cycle 876 (iOS) - parcel-media feedback i18n

Android origin: 75c0d54c (localized parcel-media feedback
in WorldScreen). Six world_screen_parcel_media_* keys
catalogued x11 verbatim (%1$s -> %1$@, fr escape
unescaped), typed L10n.World.parcelMedia* + allKeys,
ParcelMediaFeedbackLabels seam in ParcelAudioPolicy.swift
(English degradation per field, locale init, toggle/open/
no-media feedback mirroring Android WorldScreen logic),
4 XCTest.

No iOS parcel-media feedback emitter was verified, so no
production caller is claimed - seam-ready, disclosed.
Wire the toggle/open actions through the seam with labels
resolved in the in-app locale when the host surface is
confirmed. iOS parameters: touch single-window safe-area
HUD/sheet feedback + VoiceOver announcement, strict
lifecycle (pure lookup, nothing persisted); never copied
from macOS. UNVERIFIED-ON-APPLE (no Xcode).

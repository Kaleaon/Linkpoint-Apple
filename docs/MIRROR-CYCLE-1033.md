# Mirror cycle 1033 (iOS): notification tone policy

Android daee1365 added a shared tone URI readability
validator: a stored tri-state (null/blank = system
default, "silent" = silent, custom URI) resolves to a
playable tone, falling back to the default when the
custom URI is malformed or unreadable, without
modifying the persisted preference.

iOS audit at c198c518 (s1912 isUnsetTexture pin;
s1911 2818eb31 segmented-meter verified, not
duplicated): no notification-tone seam at all
(NotificationTone / toneUri / UNNotificationSound
searches empty).

Landed NotificationTonePolicy appended to
NotificationsConnectionSettingsPolicy.swift, translated
to iOS parameters: UNNotificationSound takes the system
default or a named sound file in the app bundle /
Library/Sounds, never an arbitrary URI, so the custom
arm is a bare file name with a supported extension
(aiff/wav/caf), readability injected by the host, and
the Android resolution order preserved (silent first
with readability unconsulted, absent/blank -> default,
malformed/unreadable custom -> default). Host wiring
(picker, Library/Sounds readability check, assigning
content.sound) is owed; no preference is mutated by
resolution. UNVERIFIED-ON-APPLE (no Xcode here).

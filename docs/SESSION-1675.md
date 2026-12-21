# Session 1675 (iOS): classified default title + resident UUID clip label

Android 4474993e mirrored: catalog keys
profile.classified_default_title and
profile.resident_uuid_clip_label x11 verbatim Android
social_profile_classified_ad_default_title /
social_profile_resident_uuid_clip_label, typed
L10n.Profile keys, ProfileClassifiedAndUuidClipLabels
(822/830 degradation, trim + blank-title fallback).
Wired live: classified editor buildValidatedDraft
substitutes the localized default for a blank title
before validation (was a hard validation error);
resident UUID copy button carries the localized clip
label as its accessibility value (iOS pasteboard has
no clip-label surface; visible Copy label unchanged).
Android delta since b6198ed2 also queued: Build Studio
multi-select/blank-texture 1436e802, sound-UUID clip
c0113309, mic recorder raw-exception 6049d9a1,
declutter slice 12. UNVERIFIED-ON-APPLE.

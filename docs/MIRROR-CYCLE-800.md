# Mirror cycle 800 (iOS) — sound/voice radar tracker

Android delta 45c3ab7d..d6b0eda3 is a 213-commit merge wave;
Apple 1da8d1a7..750e4b5a and 71cb2cc8 are lint-only, so they
mirror nothing out. Taken: Android 8505d3a5 peripheral 3D HUD
sound & voice radar (SoundRadar.kt), absent on iOS
(tree grep: no SoundRadar).

Landed `Linkpoint/SoundRadarPolicy.swift`: blip kind/value,
pre-projected sound/voice inputs, and the tracker contract —
disabled clears; non-spatial, muted object/owner and
loudness <= 0.002 filtered; loudness clamped 0...1; key
sound:{object ?? owner ?? sound}:{sound}; voice speaking /
not-self / not-muted with 0.25 gain floor for the caller's
pose computation; linear decay one-shot 1200 ms, loop
350 ms, voice 600 ms, expired/decayed-below-0.002 removed;
muting removes tracked blips immediately; sort intensity
desc, voice first on ties, cap 8 (max(1, maxBlips)).
+7 XCTest, pbxproj +8 lines.

iOS translation: value-type tracker owned per session,
caller timestamps (no timer — background limits), touch
ring inside the safe area when wired; scene/pose projection
and HUD overlay wiring are the queued follow-up, as are
composer wiring and mention ranking from c799.

Replica 11/11 PASS, swift_balance ([], 0) x2 via vectors.py.
UNVERIFIED-ON-APPLE (no Xcode; disk 54 GB below floor, no
downloads or heavy builds).

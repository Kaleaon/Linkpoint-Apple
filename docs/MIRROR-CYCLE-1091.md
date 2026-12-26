# Mirror cycle 1091 (iOS) - persona-switch typed failures

Apple origin since c1090: 8e762fae (s1988 themed
clickable disabled colours, not duplicated) and
dda94381 (s1989 adaptive sheet body height, Android
e0f244df, landed mid-leg, not duplicated). Android
target range 7e8b729f..d22d70f8; queued genuine
425aa110 localizes controller error strings across
23 files. Bounded slice taken: PersonaSwitchFailure.

iOS audit at dda94381: PersonaSwitchFailure /
RoleplayPersona code search 0; no persona-switch seam.
Landed PersonaSwitchFailure in OutfitActionPolicy.swift
(existing file, no new unwired Policy file): six typed
cases mirroring Android verbatim, stable localization
keys, Android English fallbacks verbatim (AO label
inlined), non-blank caller detail passes through
verbatim with no key, blank/nil detail uses the
localized fallback, AO template must carry {name}
exactly once, blank/raw-key/control-char localized
results degrade to English. XCTest x4 mirroring the
Android coordinator vectors (AO/titler/outfit partial
failures, disconnected, exception detail).

Owed: host wiring (persona switch coordinator feeding
typed failures, Localizable.xcstrings entries for the
six keys, touch sheet notice + VoiceOver), rest of
425aa110 (CrowdDiet RLVa detach reason + generic
attachment label, SwatchApplyBlockReason), COF host,
segmented/SeeAVs/badge/background hosts, on-device.
Mac persona-switch seam owed at gate, staged-only.
UNVERIFIED-ON-APPLE (no Xcode; replica + balance only).

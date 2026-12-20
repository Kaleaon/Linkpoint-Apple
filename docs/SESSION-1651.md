# Session 1651 — AO codec canonical sit-mode decode

CI on `eddad618` (s1650 AO model/codec): simulator
FAILURE, exactly 2 tests —
`testStoreFileRoundTrip` and
`testStoreLegacyUppercaseFallbackAndMigrationOnSave`.
Both: decoded profile differed from the original only
in `sitOverrideMode` (explicit `.off` / `.always` vs
original `nil`). Encode writes the resolved mode;
decode stored it back as explicit, so a legacy set
never round-tripped identically.

Fix (wire format unchanged, Android-compatible):
decode canonicalizes — `.off` / `.always` are exactly
what the legacy `overrideSits` boolean derives, so
they decode to nil explicit mode; only `.smart`
(not derivable from the boolean) stays explicit.
Resolved mode and `overrideSits` are unchanged in
every case. Explicit `.off` / `.always` sets
canonicalize to the legacy form on decode (same
resolved behaviour, pinned by test).

Parent `f908743c` (mirror c825 picker generation).
Android `f6aba4f1` is FrameTiming benchmark/merge
only. UNVERIFIED-ON-APPLE until simulator CI on
this commit.

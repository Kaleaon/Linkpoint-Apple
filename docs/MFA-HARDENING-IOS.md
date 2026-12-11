# MFA hardening — iOS (mirror cycle 418, STAGED)

Target: Android PR64 `e46dd861` MFA hardening, per coordinator
brief. iOS translation (Swift/SwiftUI, touch, single-window,
safe areas; NOT a macOS/Android shell copy). Pure policy in
`MfaHardeningPolicy.swift`; shell binds a SwiftUI `TextField`
(`.oneTimeCode`, `.asciiCapable`, no autocapitalization/
autocorrection, 44pt target) — live wiring is catch-up.

## Contract

1. `sanitizeMfaToken`: strip whitespace incl. U+00A0/U+2007/
   U+202F, `-` + U+2010..U+2015 + U+2212; cap 32.
2. Failure `reason`/`error_code` fall back to each other when
   blank (trimmed); `mfa_hash` trimmed, empty → nil.
3. `rejectedCode` = code `mfa_failed` OR reason `mfa_failure`
   OR sanitized submitted token non-empty.
4. `remember=false` clears the stored MFA hash.
5. MFA field shows if NeedsMfa OR grid agni/aditi OR input
   non-empty; input filter alphanumerics/space/`-`, cap 32;
   `canSubmit` gates Working, blank name, empty password,
   no ToS, custom start without destination, NeedsMfa with
   empty sanitized token.
6. Account change clears MFA input + prompt (+ rejected flag);
   error shows iff `rejectedCode && sanitized.isEmpty`;
   submit label `Verify & Log in` while the field shows.

## Gaps

- G-418-1: s896 landing — staged only, no push to
  Kaleaon/Linkpoint-Apple; needs Joe's go-ahead (not re-asked).
- G-418-2: verify at landing vs Android source: fallback
  direction (reason↔error_code modelled both ways), whether
  stored-hash retention keeps an existing hash when no new
  candidate arrives, label condition (field-showing vs
  NeedsMfa-only), grid-name casing/trim.
- G-418-3: live SwiftUI login wiring + Keychain hash storage.
- G-418-4: Xcode proof — Apple proof pending (no Xcode here).

## s1014 source verification (2026-12-10) — G-418-2 CLOSED, 4 fixes
Verified vs Android head a3f1665c (Login.kt describeFailure/
buildParams, LoginScreen LoginMfaUiLogic + submit label,
ViewerHost login): (1) NO reason<->error_code fallback — each
trimmed+lowercased, known lookup reason-first, derived code
mfa_challenge->mfa_required / mfa_failure->mfa_failed;
error_code "mfa_failed" alone derives login_failed, not
rejected. (2) remember=true with no fresh hash KEEPS existing
stored hash; remember=false clears. (3) Grid match is exact
canonical key "agni"/"aditi", no trim/case fold. (4) Submit
label "Verify & Log in" iff NeedsMfa, not field-showing.
Policy+tests+vectors updated; vectors 82/82 PASS,
swift_balance ([],0) both Swift files. Also noted for wiring:
fresh token suppresses stored hash on the wire (hash sent ""
when token non-empty, else trimmed take(256)); MFA-required
failure purges stored hash.
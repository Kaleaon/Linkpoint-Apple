# Mirror cycle 522 — iOS — Android PR #366 Buy Land covenant timeout + inline purchase error

Landed in Apple session 1176 (2026-12-13) after the session lock cleared; originally staged, not landed: Apple session 1174 START 2026-12-13
~02:20 CST (Appetize verdict on 00587ac1, read-only, may land
a fix) was still in flight with no completion line at leg
start (~02:26) and at staging, so per the session-lock rule
neither the cycle-521 staged piece (`c521-stage/`,
RebindDialogInputForwardingPolicy + 12 tests, PR #346) nor
this slice was landed, and no locked file (STATE.md, heads.py
— which holds s1174's executed Appetize script — or the Apple
remote) was touched. Apple head verified read-only via PAT:
00587ac1f680d6e453cea9501ac5f057afea6dbc (s1173 fix, stable).
Landing order when the lock clears: c521 first, then c522,
each chained onto the then-fresh Linkpoint-Apple head, Swift
files + docs/MIRROR-CYCLE-52{1,2}.md, pbxproj C521/C522 cloned
lines (dup-ID sweep), head re-read separately immediately
before each PATCH, tree/parent/content verified, STATE +
tracking goal_a00b6e7ea298. UNVERIFIED-ON-APPLE, Appetize owed.

PR #366: merge 1b188f0068d1c536332b76c0c0b6f2d30a7efe79
(head 705bb7a5456b58ac93de466dc0cce737665ed965, base
fea8865c9b9f31272fa3ee10196a6c05cac631ca, 3 files +128/-29),
read exactly via PAT gh.py (GH_LIMIT=1000000); merge is an
ancestor of Android head aaf71c41 (compare ahead 63).
BuyLandModal.kt +85/-27, strings_commerce.xml +3,
BuyLandAndCommerceUiTest.kt +40/-2. Semantics: covenant
request in the (covenantId, retryNonce)-keyed effect; thrown
request fails with message/localized fallback; 8_000ms
no-reply timeout fails localized; reply in time cancels the
timeout; Retry full-width, ≥48dp, test-tagged, clears
submission error, bumps nonce, discarded runCatching gone;
rejected/disconnected purchase shows an inline polite-status
error banner above the divider/action bar AND forwards to
onStatus; banner clears on ownership-mode, group, covenant-
acceptance edits, covenant retry, or sent submission;
disconnected string localized.

iOS slice: `BuyLandCovenantPurchaseErrorPolicy` pure decision
surface + 12 XCTest. Touch sheet parameters: 48pt full-width
Retry (above the 44pt iOS floor), banner above the action bar
inside the bottom safe area, icon+text (never colour-only),
polite VoiceOver announcement, timeout task cancelled on
sheet dismissal/scene deactivation. No prior iOS BuyLand
covenant/submission-error policy existed (grep + Apple STATE).

Defects in the origin not copied: (1) Android arms the 8s
delay only after requestEstateCovenant() returns, so a hanging
request never times out — deadline armed at request start;
(2) stale-timeout safety relies solely on effect cancellation
— generation token must also match; (3) raw exception messages
shown to the user — sanitized/capped detail or localized
fallback; (4) banner not cleared when the parcel/price target
changes — targetChanged clears.

Catch-up: G-522-1 live wiring (Buy Land sheet state, timeout
task + generation, Retry/banner views, Localizable entries for
the three new keys, VoiceOver post); G-522-2 Appetize verdict
after landing c521+c522. Policy-only, no live wiring claimed.
Disk 64 GB.

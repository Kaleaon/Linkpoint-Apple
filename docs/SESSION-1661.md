# Session 1661 — CI repair: 9 stale tests + guardrail passthroughs

CI verdicts: 0538675b (c832) simulator 4774 tests /
macOS 4781 tests, both 9 failures, same set; visionOS
failed in vtool (`not enough space to hold load
commands` on the synthesized xros framework — queued,
not this chunk); guardrails failed localization lint
with 19 errors; device build still in progress at
audit. 28ca9a9e and 9db1386e show lint-class failures
only so far. Android delta 0f4fd62e..54183e81 (7,
PR #2293): announcement plurals (5 counted chat
announcements become CLDR plurals in all locales —
genuine mirror candidate, queued), CI/lint fixes and
refactors with no iOS equivalent.

The 9 failures were all stale expectations left by
c829-c832, not product regressions; this session
aligns the tests with the landed trunk behaviour:

- ClientAoTests: forward+crouch now detects
  crouchWalk (animation still falls back to crouch);
  FALL/TYPING fromKey resolve to the new slots.
- ClientAoZhaoParserTests: the card names 13 of 24
  slots; drop the stale singular missing-animation
  assertion (3 missing, plural form asserted).
- LocalizedStringsTests: coreKeys 470 -> 478.
- NotecardLocomotionTests: ground-sitting beats
  seated (c829 trunk precedence).
- SharedStateSimStatsPolicyTests: single-pass render
  keeps an inserted %1$@ literal (not %%).

Catalog: the six c830 autopilot_announce entries sat
out of canonical order (2 order violations); sorted
textually, parsed content identical, whole catalog
now in canonical order.

Guardrails: shell.chat.announce_row_announcement and
announce_sender_header are placeholder/punctuation-only
formats, allowlisted globally; transactions
receipt_details (de Details) and receipt_status
(de/pt-BR Status) are audited cognates, allowlisted
per-locale. That covers all 19 lint errors.

Verification: swift_balance via vectors.py import on
every edited Swift file; catalog JSON parse + content
equality + canonical order asserted; allowlist JSON
parse; no trailing whitespace. UNVERIFIED-ON-APPLE
(Linux sandbox, disk 56 GB, no downloads).

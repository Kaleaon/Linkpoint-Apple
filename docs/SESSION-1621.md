# Session 1621 - chat history recall wiring

CI at audit: c803 9555a89a builds in progress, strict lint
606 (wrapArguments 556, indent 47, sortImports 2,
blankLinesAtStartOfScope 1 - the last three plus 14 wrap
in the new Slash tests are c803 regressions, fixed here).
a007e5c7 simulator + device SUCCESS, macOS FAILURE (log
404, annotations notice-only), guardrails FAILURE:
unreachable Swift files 19 > ceiling 17, the two
non-allowlisted are ChatInputHistory.swift (c798) and
SoundRadarPolicy.swift (c800). visionOS failure is
`unknown platform: visionossimulator` toolchain infra.
df8dbc25 macOS SUCCESS 4674 tests.

This session wires the c798 ChatInputHistoryBuffer into
both composers, taking unreachable 19 -> 18 (SoundRadar
pose/HUD wiring is the remaining one; ceiling not raised,
no allowlist entry added):

- Shared group/IM composer (ChatMessageComposerView) and
  local chat pane (LocalChatPaneView) each own a buffer.
  Successful sends record the expanded line; local
  consumed/macro/navigation outcomes record too,
  not-connected/empty do not.
- Recall strip above the composer (safe area, 44 pt
  targets): previous/next chevron buttons with Android
  social_chat_history_prev/next_cd labels, plus the
  social_chat_history_recalling caption while recalling -
  3 keys x11 verbatim from Android strings_social.xml
  c5e2ceba (catalog 4696 -> 4699), typed
  L10n.Shell.Chat.history* + allKeys.
- Hardware Up/Down via onKeyPress gated by
  shouldHandleHistoryKey (single-line fields cycle;
  plain arrows keep cursor movement in multi-line text).
  Manual edit during recall cancels it, so Next never
  overwrites an edit; stepping past the newest restores
  the preserved draft. Auto-replace is synced on recall.
- c803 lint regressions fixed: sortImports in Slash
  tests, blankLinesAtStartOfScope in the policy, and its
  14 wrapArguments sites rewritten one-argument-per-line
  with the closing paren at call indent.

UNVERIFIED-ON-APPLE: no Xcode in this sandbox; disk
below floor, in-memory only. Verification: Android x11
verbatim asserts, buffer replica, swift_balance via
vectors.py import, catalog re-parse with pre-existing
entries unchanged, readback.
Next: SoundRadar pose/HUD wiring (unreachable 18 -> 17,
guardrails green), macOS a007 failure cause, remaining
indent 47 / wrapArguments debt, on-device.

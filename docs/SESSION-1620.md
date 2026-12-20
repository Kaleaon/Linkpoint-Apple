# Session 1620 - label-value / nested-ternary indent

CI: 9ba3cf17 ShellCheck completed FAILURE (guardrails outfit
copy wiring, queued - ceiling not raised); db99048c no
check-runs; 01550056 ShellCheck FAILURE; df8dbc25 macOS
SUCCESS, visionOS FAILURE (infra), guardrails/ShellCheck
FAILURE, Swift Lint/Appetize/device in progress.
f7c4753e Swift Lint log re-parsed in-memory: 662 total
(wrapArguments 537, indent 98, rest cleared s1617-s1619).

Landed 36 indent fixes, each exactly -4, whitespace only
(stripped content identical asserted):

- Label-alone value x8 sites (ChatScreenView keywordMatcher/
  keywordHighlightStyle/identifier/resolvedName/isLoading,
  SharedChatComponents resolvedName/isLoading/identifier):
  value and its nested call lines dedent to the label level,
  extending s1619. A label-alone scan of both files found
  exactly these sites - no unflagged counterexample.
- Nested ternary x3 (ChatScreenView, SharedChatComponents
  background; Minimap status): inner ?/: align with the
  outer ?/:.
- Member-chain continuation (MapRadarLogoAccessibility
  .localized x2, .formatted block; .opacity in the ternary
  groups above): aligns with its ternary branch.

Excluded: MapRadarLogoAccessibility 631 (||) and 749 (??)
operator singletons - the following line is unflagged, so
the expected level is not derivable without SwiftFormat.
Remaining indent: AutoBugReporter guard continuations,
UiSoundCachePublishPolicy, AppLocalization #if closure,
AccessibleStatusAnnouncer695Tests closing arguments, and
wrapArguments 537 - all queued.

UNVERIFIED-ON-APPLE (no Xcode; disk below floor, no downloads).
Verification: swift_balance via vectors.py import, exact
line-content asserts, stripped-identical check, no trailing
whitespace, readback.

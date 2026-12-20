# Session 1648 — expanded/collapsed VoiceOver state (Android 19487cf3)

CI at audit: `3a3c17b9` (s1647) lint/strict/ShellCheck
FAILURE, builds not yet reported; `cf76c499` (s1646)
device + macOS SUCCESS, simulator in progress, visionOS /
guardrails / lint / strict / ShellCheck FAILURE. Android
delta since `a3d4437f`: 3 commits, FrameTimingBenchmark
test fix + merges — Android-internal/test-only.

Mirrored Android `19487cf3` "localize expanded/collapsed
TalkBack state defaults": the existing
`a11y_state_expanded` / `a11y_state_collapsed` resources
(2 keys x11 locales) become the defaults, and the
non-composable modifier requires explicit localized
labels so no trigger silently announces English state.

iOS had no expanded/collapsed state keys and no state
value on its custom expandable triggers (native
`DisclosureGroup` surfaces already announce state in the
system locale and are untouched):

- `ExpandableStateLabels` in AccessibleControls:
  `resolve(expanded:in:)` with no English-default overload
  (callers pass the in-app locale, mirroring Android's
  required-labels rule); blank/raw-key/specifier/control
  values or an identical expanded/collapsed pair degrade
  to the distinct English pair.
- Typed `L10n.Shell.Accessibility.stateCollapsed/stateExpanded`
  + `allKeys`; catalog
  `shell.accessibility.state_collapsed/state_expanded`
  +2x11 verbatim Android, 4771->4773 keys, pre-existing
  entries asserted unchanged, textual insertion only.
- Real wiring: `.accessibilityValue` on the Places search
  inspect toggle and the landmark favorites bar toggle
  (both custom expandables, in-app locale).
- 6 XCTest vectors in LocalizedStringsTests.

UNVERIFIED-ON-APPLE (no Xcode here; CI is the proof).

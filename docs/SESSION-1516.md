# Session 1516 — keyword catalog keys completed

Stitch merges landed past s1515 (Sell Land G-701-1,
inventory sharing, L10n migration with CI lint,
AO/ZHAO, EEP resolver, outfit editing): most
keyword settings labels gained catalog keys there.
This slice finishes the remainder.

- 10 new `shell.sound.keyword_*` keys, all 11
  locales (machine-quality, native review owed, no
  English passthroughs): list field + prompt,
  preview field + prompt, four highlight-style
  names, badge label + accessibility label.
- Typed constants + `allKeys` entries in
  `L10n.Shell.Sound`; catalog entries inserted
  textually at sorted anchors (every pre-existing
  entry byte-unchanged, verified by parse compare).
- Call sites: `SoundSettingsView` fields/style
  picker and `KeywordAlertBadgeView` now resolve
  through the catalog; stale verbatim-label
  comments updated.
- The editable preview sample sentence stays as
  sample content, not UI chrome.

CI at session start: 5a2dc8ce queued, 56fd3d9d
cancelled (superseded), a4477dfb Swift/Appetize
cancelled with Lint queued, later heads pending.
Prior pattern Lint SUCCESS, Swift / Appetize
FAILURE on pre-existing layers.

UNVERIFIED-ON-APPLE (no Xcode here): swift_balance +
catalog parse/parity replica only.

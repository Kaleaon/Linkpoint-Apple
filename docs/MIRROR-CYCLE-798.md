# Mirror cycle 798 — iOS leg (landed cycle 799)

Target: Android `31748b7ac02763906e8ab255e08b774401785b27`
"Add shared chat input history recall and @mention autocomplete"
(queued composer-assist contract from cycle 797).

Audit at Apple head `36a748d6` (s1613 landed `3e68af25` mid-leg,
indent-only): the @mention half already exists on iOS —
`MentionCompletion` trailing-prefix + candidate chips in
`ChatModernisation.swift`, wired in `ChatComposer.swift`
(max 8 chips, self excluded). It is not duplicated. Remaining
mention deltas vs Android (distance ranking, word-boundary
token match beyond first name, cursor-span replacement) stay
queued; iOS has no distance-annotated candidate pool surface.

Genuine gap: no sent-message input history recall anywhere in
the iOS shell (grep: no InputHistory/recallPrevious/sentHistory).

Staged (UNVERIFIED-ON-APPLE, no Xcode; disk 54 GB below the
55 GB floor, light work only):

- `Linkpoint/ChatInputHistory.swift` — `ChatInputHistoryBuffer`
  value type mirroring the Android core contract exactly:
  cap 50, blank lines ignored, consecutive duplicates
  suppressed, oldest evicted, draft preserved on entering
  recall and restored past the newest line, manual-edit
  cancel, clear, pure `appendLine`, and the hardware-key gate
  (plain Up/Down single-line only, Control required in
  multi-line text).
- `LinkpointTests/ChatInputHistoryTests.swift` — 6 XCTest
  cases mirroring the Android history test cases.

iOS translation: touch recall chip row above the keyboard
inside the safe area (single-window composer) plus hardware
keyboard Up/Down when attached; one buffer per thread; draft
survives recall and backgrounding. Wiring owed at landing:
composer state owns the buffer, send records the line, manual
edit cancels recall, chips/key commands call
recallPrevious/recallNext, pbxproj entries for both files.

Verification: swift_balance ([], 0) x2 via vectors.py import;
Python replica of the buffer contract PASS; no trailing
whitespace. No push this leg: s1613 held heads.py at leg start
and disk is below floor — stage only, land next free cycle.

Landed mirror cycle 799 on Apple head 8d81194f with pbxproj
entries for both files. Composer wiring (buffer ownership,
send-records-line, recall chips/key commands) and mention
distance ranking remain queued. UNVERIFIED-ON-APPLE.

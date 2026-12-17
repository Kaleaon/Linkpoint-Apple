# Session 1410 (iOS) — ViewerNotice descriptor rewire

G-685-1 first slice, on parent
a4d5180d533a2c14dc7ae542afacddd5dad0fef8 (c685
LocalizedMessage call-site factories).

`ViewerNoticeKey` now emits a structured `LocalizedMessage`
descriptor: the six session/chat keys covered by the c684
factories (`session.caps.unreachable`,
`session.circuit.no_answer`,
`session.disconnected.by_simulator`,
`session.disconnected.no_response`,
`chat.session.closed_reason`, `chat.invite.failed`) go
through those factories; the other fourteen notice keys
carry their substitutions under their own catalog key.
`localizedMessage(locale:substitutions:resolver:)` renders
through the descriptor's jargon-guarded
`userFacingRendered`, with a plain fallback derived from
the resolved template (placeholder clauses removed), so a
substituted protocol diagnostic no longer reaches the
banner/inline slots verbatim. Clean substitutions render
exactly as before; `SessionLifecycleStore`,
`CameraView`, and `TextModeView` call sites are unchanged.
Tests pin descriptor identity and the guard in
`LocalizedMessageCallSitesTests`.

CI on a4d5180d at session start: Swift Lint & Format
49935372159 FAILURE (SwiftFormat step; SwiftLint strict
skipped), Lint 49935372158 cancelled, Appetize 49935372289
queued. SwiftFormat lists 20 files / 821 requiring
formatting. This landing fixes the four LocalizedMessage
files (blankLinesAtStartOfScope after the opening brace,
4-space indent inside the test `#if canImport` blocks).
The other 17 files are catch-up G-685-2 (wrapArguments in
InventoryFindOriginal/InventorySharePicker tests and
sheet, modifierOrder in EventReminder files,
spaceAroundOperators in J2kSizValidationPolicy,
sortImports, blank-line and trailing-comma singles) —
fix before SwiftLint strict can run at all.

Still owed: voice-surface error call sites onto the
factories, G-685-2 format sweep, CI/Appetize verdicts on
this commit and a4d5180d, G-682-1/G-678-1/G-679-1.

UNVERIFIED-ON-APPLE (no Xcode on this VM; balance +
replica checks only).

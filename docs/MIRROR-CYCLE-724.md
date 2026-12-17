# Mirror cycle 724 — iOS leg

Android `9992110a..937ba33d` was a 217-commit merge burst; the
newest merge is PR #1738 (persist notecard drafts; 65,536-byte,
connection, and copy guards). The bounded iOS slice landed here is
the byte-limit guard, which iOS lacked entirely:
`NotecardEditorRules.canSave` never looked at the body, and the
editor showed a bare byte count with no limit.

- `NotecardEditorRules.maxBodyBytes = 65_536` (Second Life
  `MAX_NOTECARD_TEXT_LENGTH`; Android
  `NotecardParser.MAX_NOTECARD_BODY_BYTES`), `isOverLimit(_:)`, and
  `overLimitBy(_:)` over UTF-8 bytes.
- `canSave` now takes the body and refuses an over-limit save in
  both create and edit modes (Android blocks the save the same
  way; exactly 65,536 bytes still saves).
- `NotecardEditorView` counter reads `N / 65536 bytes UTF-8`,
  turns red over the limit, and shows a live-region warning
  naming the overage — touch/sheet parameters, no desktop copy.
- XCTest boundary vectors: at-limit, one-over, multibyte
  (32,768 x U+00E9 = 65,536 bytes).

Catch-up from #1738: persisted notecard drafts, the connection
guard on save, copy guards, embedded-item payload byte counting
(Android counts the payload text; iOS counts the editor body),
and localized strings for the new notice.

UNVERIFIED-ON-APPLE (no Xcode in this sandbox; balance + replica
checks only).

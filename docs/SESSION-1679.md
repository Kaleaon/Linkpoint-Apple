# Session 1679 (iOS): collapse idle chat assist strip

Android `86f23a98` collapsed the chat composer assist strip
to zero height when idle (it renders only while `@mention`
suggestions or active sent-message recall are present),
moved the recall entry point inline into the composer row
(shown with history, not recalling, empty draft), and made
IME mention selection commit immediately instead of
deferring past the composing span.

iOS showed the history row whenever recall was possible,
i.e. whenever any sent history existed. This session gates
the row on active recall (`ChatComposerAssistPolicy`), adds
the inline chevron-up recall trigger beside Send on an
empty draft (44 pt, `chat_composer_history_recall`,
localized previous-history label), and exposes
`ChatInputHistoryBuffer.hasHistory`. Mention chips already
commit immediately on iOS, so there was no deferral to
remove. Hardware Up/Down recall is unchanged.

UNVERIFIED-ON-APPLE (Linux sandbox, no Xcode).

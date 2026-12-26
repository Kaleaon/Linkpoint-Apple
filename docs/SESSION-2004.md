# Session 2004 - slider numeric-editor focus return

CI f97af631 (mirror cycle 1101 heading inset) and
a0a9e3f6 (session 2003): Lint / Swift Lint / Appetize
all completed/failure (standing class). Android
bcfc3197..c03081c0 ahead 2 is spotless + a chat
composable brace fix, no iOS contract.

Queued arm taken from Android `2f76d674`: the slider
numeric editor returns focus to its value chip on IME
Done. Removing the focused editor can transfer focus
to another text field (e.g. a studio search field),
keeping `textInputFocused` stuck true; `clearFocus`
alone did not reliably prevent that transfer, so
Android requests focus on the non-text value chip and
only falls back to `clearFocus` when that request
fails. Its commit path also closes the editor before
clearing focus so the resulting blur cannot re-enter
the commit.

iOS audit at f97af631: `AccessibleLabeledSlider`
shows a read-only formatted value - there is no
numeric editor, value chip, or `parseSliderNumericInput`
host to wire. Landed the verdict seam in
`AccessibleControls.swift`
(`SliderNumericEditorFocusPolicy`): close action
(none without editor focus / return to chip / clear
fallback), commit step ordering (close, clear, commit
parsed value last; no-op when not editing or
unconfigured), and the blur-commit gate. 6 XCTest.

Host wiring owed: numeric editor + focusable value
chip on `AccessibleLabeledSlider` consuming this
policy (`@FocusState` editor, chip return target),
plus the remaining `2f76d674` arms (IM close sibling -
no iOS close chip host in the switcher strip yet;
frosted labelProvider scope).

UNVERIFIED-ON-APPLE (no Xcode here); replica 8/8 and
swift balance only. Disk 54G below floor, source-only.

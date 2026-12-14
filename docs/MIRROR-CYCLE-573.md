# Mirror cycle 573 (iOS) — AO docked-viewport convergence

Verify pass over cycle 572 (`b718cfb3`, AO moved
`.modalSheet` -> `.dockedViewport`): confirmed non-modal
(no scrim, viewport interactive), peek/compact/expanded
detents with velocity snap and tap cycle, safe-area /
keyboard geometry, 44pt touch target, VoiceOver
label/value + adjustable order — all in iOS parameters
(touch, single window, safe areas).

Real gaps found and closed as one contract slice in
`DockedViewportPolicy.swift` (+5 XCTest, no new files):
no Escape-equivalent collapse, no focus/VoiceOver return,
AO live preview only implicit. Now: VoiceOver escape
(two-finger scrub), hardware Escape, chevron and swipe
collapse two-stage (expanded/compact -> peek, tool open,
preview live, focus on handle, "Docked panel, peek";
peek -> dismiss, focus returns to the invoking control
or the viewport if it is gone, "Panel closed"); close
button is the one single-step dismiss; a downward swipe
dismisses only from at/below peek (under half peek
height, or flung down at peek) so expanded can never
jump straight to dismissed; `previewRemainsLive` is
explicit per host and per host-plan at every detent.
Modal tools: escape/close dismiss, chevron/swipe no-op.

UNVERIFIED-ON-APPLE: no Xcode here; swift_balance +
python replica only. Catch-ups: G-573-1 live wiring
(DragGesture dismiss threshold, accessibilityEscape
action, hardware-keyboard Escape, focus-state return to
invoker, announcement posting); G-573-2 Xcode/Appetize.

# Mirror cycle 663 (iOS) — G-662-1 finals + macOS gate fix + G-528-1 pad/action

## CI verdicts (G-662-1 finals)

- `df17c43f` Appetize `49783648043` FAILURE: simulator
  `153373929678` sole failure UiFontScaleTests:395
  (21.5 vs 21.25), macOS `153373929804` sole error
  TeleportProgressView:193 type-check timeout, iphoneos
  `153373929760` SUCCESS, visionOS known non-blocking.
  Both layers fixed by s1378 `f0dfd29c`. Lints SUCCESS.
- `cc441af8` (cycle 662): Lint `49786349785` + Swift Lint &
  Format `49786349857` SUCCESS; Appetize `49786350002`
  in progress at check — iphoneos `153388983681` SUCCESS,
  visionOS failure known, simulator running, macOS
  `153388983709` FAILURE (new layer below).
- `f0dfd29c` (s1378, parent of this commit): both lints
  SUCCESS, Appetize `49790559945` pending at check.

## Landed: macOS app-target gate fix (cc441af8 layer)

The macOS job's sole errors: `SocialChatStore` has no
`imChatEntries` / `scriptDialogs` / `answerScriptDialog` /
`answerScriptDialogText` (MessagesView, ScriptDialogView)
and `DetachedConversationSheet` not in scope. Those members
were gated `#if canImport(UIKit)` while the views compile in
the macOS app target. Following the c660 precedent in the
same file, they now gate on `#if !SWIFT_PACKAGE`: the types
are platform-neutral app-target types (ImChatEntry in
LocalChatModel, ScriptDialog in ScriptDialog.swift), excluded
from SwiftPM LinkpointCore either way, so SwiftPM behaviour
is unchanged and iOS is unchanged. `macroPreferences` /
`onApplyMacroSettings` stay UIKit-gated (no macOS consumer
in the error set). DetachedConversationSheet uses no UIKit
API; same re-gate in ChatModernisation.swift (already
SwiftPM-excluded).

## Landed: G-528-1 pad/action bottom-slot consumer

The bottom-controls row now solves
`HudMeasuredSlotLayout.solveBottomSlots` from live viewport
geometry, safe areas, pad style (joystick/D-pad), seated /
flying, worn-HUD and chat-bar visibility. The spacer keeps
the solved horizontal gap between movementPadBounds and
actionClusterBounds (minus the row's own padding/spacing,
so wide viewports do not overflow); on narrow viewports
where the solved gap cannot carry the row padding, pad and
cluster cap at their solved widths (+ their 12 pt padding),
anchored to their safe-area edges. Degenerate geometry
keeps the previous uncapped row. iOS parameters only:
touch, single-window, safe areas; no macOS code/settings.

## Not done here

- Minimap-bounds consumer (no minimap overlay in the world
  host yet) and stand-button bounds consumer (no stand
  button in the host/cluster yet) remain G-528-1 remainder.
- Appetize finals on `cc441af8` simulator, `f0dfd29c`, and
  this commit (G-663-1): macOS job past the gate layer is
  the proof for the fix above.
- UNVERIFIED-ON-APPLE: no Xcode on this VM; balance/replica
  only. CI is the Apple proof.

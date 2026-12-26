# Session 2014 - material editor compact rows

CI 9132255c + 13c0a8d9: Lint / Swift Lint / Appetize
all completed/failure (standing class). Android
8ac415b3..93baec5f ahead 38: merge/lint/snapshot
trains plus ef414c6e MaterialEditorDialog safe-area
+ IME insets and adaptive compact rows, 039fa2a1
passive nearby-chat toast, 88b7f8dd RLVa reach-block
extraction (the latter two are mirror c1108's
probed targets, not duplicated here).

iOS audit at 9132255c: no material_editor_dialog
host and no two-column grid seam (code search 0/0);
the docked material panel is a selector opening
Build Studio. EntityHeaderTrailingStackPolicy
(s1947) already carries the 360pt/1.5 header rule.

Landed MaterialEditorCompactLayoutPolicy appended
to SheetPaneTitlePolicy.swift, iOS parameters
(touch, single-window, safe areas, Dynamic Type
effective scale, software keyboard):

- Ultra-compact = window < 360pt or effective
  scale >= 1.5; header actions stack on
  ultra-compact or container < 360pt (360@1x inline,
  360@1.5x stacked, 320 stacked - Android tests).
- Save As / Save action row stacks vertically only
  on ultra-compact or container < 312pt; a wide
  window with a 320pt pane stacks the header but
  keeps actions side-by-side equal width, 48pt
  floor.
- Colour swatches: two columns at container
  >= 340pt and scale < 1.5, else one; unmeasured
  container collapses (Android grid rule verbatim,
  flagged: it differs from the header garbage rule).
- Alpha-mode and UV-slot chip rows wrap (flow
  8/8); texture rows 56pt min height, 44pt thumb,
  clear only with asset + enabled, browse always.
- Content insets: bottom = max(safe bottom,
  keyboard), never summed; garbage sanitises to 0.

4 XCTest. Owed: material editor dialog host
consuming the verdict, docked-host mounting/menu
wiring places/outfits/script-debug/terrain,
particle-owner chip host, phototools drawer/
chat-banner token consumers, minimap/top-banner/
keypad hosts, on-device. UNVERIFIED-ON-APPLE.
Mac material-editor compact seam owed at gate,
staged-only.

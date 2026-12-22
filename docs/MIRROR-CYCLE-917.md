# Mirror cycle 917 (iOS) - desktopAdaptation tokens

Origin audit, Apple 193a841f..9cf03185 (s1763
studio-plan count-aware plural): sound. countPosition
keeps template argument order while quantity selects
the CLDR category; defaults leave existing callers
unchanged; ru few/many covered. Flagged, not fixed:
pluralMessage rejects any render containing a literal
percent or brace (safe fallback, would mask a legit
template); countPosition past the argument count
clamps silently; resolve() one/other fields remain a
single localized() read, so the wizard caller must use
message(for:locale:) or quantity 1 renders Other in
localized labels. CI 9cf03185 Lint/Swift Lint/Appetize
all completed/failure, standing class.

Android 2f3707b9..071dba0a (PR #3037, ahead 14):
desktopAdaptation 24-field token schema + generated
palettes, LookResolver floater chrome (isSweepDesk
CHAMFER exclusion, elbow badge, actionButtonAlpha
WCAG AA), Inventory sheet extraction refactor.
Android head has since moved to b4fcafab (test-only).

iOS mirror, translated: the token contract lands
verbatim as data in SemanticLookPrimitivesPolicy.swift
(DesktopAdaptation.default); menuBar/taskbar tokens
are carried, not rendered -- iOS single-window has
neither. SheetChromeAdaptationPolicy derives the
sheet header: 44 pt touch floors over the desktop
26/24 values, sweep-desk pill actions + LCARS/SYS
elbow badge, chamfer excluded, outlined otherwise,
and the actionButtonAlpha resolver reusing
ColorContrast. No bevel/titlebar grammar (win95 head
is .sweep on iOS, pre-existing divergence).

Owed: per-palette desktopAdaptation tables, sheet
caller wiring, wizard caller for s1763 plurals,
on-device proof. UNVERIFIED-ON-APPLE.

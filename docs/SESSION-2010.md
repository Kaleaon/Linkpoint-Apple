# Session 2010 - Phototools pinned-footer spacing

CI 3108ed3b and b7f8f7ff all completed/failure
(standing). Android delta since e306e79c ahead 0,
so this takes the queued 15db9287 arm: the
PhototoolsDrawer pinned capture footer column
spacing listSpacing -> compactSpacing, so the
capture bar stays pinned at 380dp panel height.
The chat-composer arm of 15db9287 landed s2000.

Android tokens read live at e306e79c
(LookResolver.densityTokensFor): compact/list
spacing 4/6 compact, 6/10 standard, 8/14
comfortable; Swiss Grid and Frutiger Aero
override compactSpacing to 8, Bottom Terminal
to 6, Frutiger/terminal listSpacing follows the
pack gap; compact-density mode forces the
compact tokens, keeping a compact pack's list
spacing clamped to its gap in 4...6. Footer rows:
freeze-frame/hide-HUD (every mode except video),
stage avatars, capture row. Drawer body holds
compactMinBodyHeight 112 and bodySpacingOverride
8 so the tab body neither crushes to 0 nor
unpins the footer.

iOS audit at 3108ed3b: no phototools drawer host,
no densityTokens seam, no
phototools_pinned_capture_bar identifier (code
search 0/0/0). Landed the pure
PhototoolsPinnedFooterPolicy verdict in
SheetPaneTitlePolicy.swift + 5 XCTest: footer row
spacing is compactSpacing per profile/override,
tab-body listSpacing retained for the saving
comparison (comfortable photo saves 12pt over
two gaps), row/gap counts by capture mode,
freeze row hidden only in video, 112/8 drawer
constants, garbage gap sanitises to the profile
list spacing. No fake drawer rendered.

Owed: phototools drawer host consuming the
verdict (freeze/stage/capture rows, tab body at
listSpacing), density-token producer from the
resolved look, region-debug/emoji/ThemedDialog
hosts + terrain/snapshot/presets chips,
LiquidGlass book/compact producers + shell host,
segmented/slider/IM/Frutiger/minimap hosts,
on-device.
UNVERIFIED-ON-APPLE (no Xcode on this VM;
balance + replica only).

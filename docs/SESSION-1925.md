# Session 1925 - floater elbow gate on split frame

CI c7e5269e Lint failure standing, Swift Lint/
Appetize queued; f7598e5d Lint failure standing,
Swift Lint/Appetize cancelled. Android
b524ba42..6f8dd890 ahead145 merge train; taken
owed e66cc1a9 (gate floater elbow chrome on sweep
layouts) with a8e48775 (isSweepDesk also requires
LCARS_SPLIT_FRAME nav chrome). Shaded clamp
b84744a4, bottom-sheet 480aef3f, GLES retained
f2247af9, unloaded-move fcf8348f, pipboy rail
ef97aa45 remain queued, not folded.

Android contract (read live at 6f8dd890):
isSweepDesk = isLcarsSplitFrame && !editorial &&
!swiss && !brutalist && head SWEEP && card not
CHAMFER; showElbowBar and elbowBadgeVisible are
both isSweepDesk && sweep.showElbowBar.

iOS audit at c7e5269e: isSweepDesk was head/card
only, plan() ignored its navChrome argument for
the sweep desk, and SheetChromePlan had no
showElbowBar token (badge only). Only lcars
(sweep/cap) and cyberpunk (sweep/chamfer) carry a
sweep head among canonical looks, and the sole
app caller (SheetChromeModifier) always passes
the layout navChrome. Landed strict
isSweepDesk(look:navChrome:) (nil is not the
split frame; editorial/Swiss/brutalist never
carry it), plan showElbowBar token sharing the
badge gate, updated the sweep-expecting test
sites to pass .lcarsSplitFrame, XCTest
FloaterElbowGate1925Tests x3. UNVERIFIED-ON-APPLE.

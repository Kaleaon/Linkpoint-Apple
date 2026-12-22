# Mirror cycle 919 (iOS) - sheet plan hardcodes

Android 73950c62 (one extraction commit since
c485a5b5, no iOS contract). s1765 palette and s1766
layout desktopAdaptation already landed; this cycle
takes their owed follow-up: plan borderWidth 2/1 and
titleLetterSpacingEm 0.14 hardcodes.

Verified live in Android LookResolver
resolveFloaterChrome: borderWidth is bevel-frame
(shadowPolicy BEVEL) or sweep-desk 2 dp else 1;
titleLetterSpacingEm is titlebar head 0.04 else
0.14; titleBarPadding start is sweep 0, titlebar 8,
else 9. iOS could not express either branch:
HeadStyle had no titlebar case (win95 canonicalLook
said sweep, so win95 sheets planned LCARS elbow
badge + pill + 0.14 spacing), and no ShadowPolicy
existed (winamp bevel planned a 1 pt border).

Landed, iOS parameters only (single-window touch
sheet, 44 pt floor unchanged):

- HeadStyle.titlebar (six cases, Android verbatim);
  win95 canonicalLook head .titlebar.
- ShadowPolicy (none/bevel/elevated) +
  SemanticLookPrimitivesPolicy.shadowPolicy(forKey:)
  table verbatim from GeneratedCanonicalLayoutPacks:
  bevel win95/winamp, none brutalist/lcars/metro,
  elevated the other 16; aliases resolve, unknown
  falls back elevated (Android byKey default pack).
- SheetChromePlan.isTitlebarChrome/isBevelFrame;
  plan(shadowPolicy:) default elevated so existing
  callers/tests keep compiling; border, leading
  padding and title spacing per Android above.
- LayoutPack.shadowPolicy + SheetChromeModifier
  caller passes theme.layout.shadowPolicy.
- 2 XCTest (plan branches, shadow table) and the
  win95 head expectation updated.

Owed: CardStyle crt/bevel/gloss/frosted cases
(pipboy/skeuomorph/frutiger_aero/liquid_glass/win95
card tokens still approximated), titlebar action
button bevel style/size grammar, studio-plan wizard
caller, on-device. UNVERIFIED-ON-APPLE (no Xcode).

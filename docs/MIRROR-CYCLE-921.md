# Mirror cycle 921 (iOS) — SurfaceChrome preview caller wiring

Android f4e70f8a..1bbaa5f8 (20 commits) is Stitch
extraction/test-loader/compile-fix churn only — no new
iOS contract. This leg advances the owed s1768 caller
wiring instead.

- `SurfaceChromePolicy.previewSurfaceWantsTranslucency`
  / `previewSurfaceIsTranslucent` (SemanticLookPrimitivesPolicy.swift):
  frosted/gloss/aqua-porcelain surface or liquid-glass/
  frutiger/psp-xmb/mac-aqua preview chrome wants a
  translucent material; all other packs and unknown/nil
  keys stay opaque (no guessed material). Reduce
  Transparency always resolves opaque.
- `LiveDesignPreviewCard` (AppearancePreview.swift, the
  Appearance Studio live preview) now reads
  `accessibilityReduceTransparency` and renders its
  background via the policy + the theme's
  `translucentSurfaceStyle` (glass-effects switch
  honoured there); opaque packs keep surfaceContainer.
- 3 XCTest cases pin the translucent set, the opaque/
  unknown set, and Reduce Transparency override.

Still owed: LayoutPackTile surface wiring, titlebar
action-button bevel grammar, studio-plan wizard caller,
scene adapter/hooks, on-device. UNVERIFIED-ON-APPLE
(no Xcode in sandbox; balance + replica only).

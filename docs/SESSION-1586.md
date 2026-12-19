# Session 1586 - device compile layer: picker/slider/Filament types

CI at 10b59473 (s1585): Lint workflows SUCCESS, static
guardrails SUCCESS (theme-token fix held), Swift Lint FAILURE
pre-existing format debt, visionOS unknown platform
visionossimulator (infra), macOS + simulator still running at
audit, device (iphoneos Release) FAILURE with 12 Swift errors
in 3 files. c8a4be6f device/simulator/macOS/visionOS all
completed failure (same layers s1584/s1585 addressed).

Fixes, each checked against the declaration in tree:
- ChangeThumbnailSheetView: PhotoPickerView is batch-only now
  (onPickBatch: [(Data, String)]); thumbnail takes the first
  pick, empty batch is a no-op.
- PhotoToolsLookControlsView x2: AccessibleLabeledSlider's
  formatter init label is formatValue:, not valueFormatter:
  (f-stop and Kelvin formatting preserved).
- FilamentWorldRenderEngine: selectFaceShader/litVariant glow
  is Float (appearance.glow already Float, Double() removed
  x2); appearance.alphaMode is GltfPbrShadowPolicy.AlphaMode,
  mapped case-for-case to LitBlendMaterialPolicy.AlphaMode
  (opaque/mask/blend); bridge.configureColorGrading first
  label is with:, not withToneMapper:; createMaterial returns
  non-optional LPFilamentMaterial, warm-up unconditional;
  applyViewFog/updateFlexiblePrims take WorldEngineCameraPose
  (the pose the frame loop actually has; both only read eye).

Verification: swift_balance ([], 0) x3 via vectors.py import,
no trailing whitespace, declaration sites read in tree
(AssetUploadViews PhotoPickerView, AccessibleControls slider
inits, LitBlendMaterialPolicy, WorldRenderEngine pose/appearance).
UNVERIFIED-ON-APPLE (no Xcode in sandbox; CI is the proof).
iOS shell only, nothing to mirror. c783 PiP l10n stage still
staged for the mirror leg.
